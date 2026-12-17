using System.Diagnostics;
using Microsoft.Win32;
using System.Runtime.InteropServices;
using System.Text;
using System.Security.Principal;
using System.ServiceProcess;
using Lda.Core.Models;

namespace Lda.Generators.Helpers;

internal static class NativeHelpers
{
    public static string MakeName(LdaSettings settings, string suffix) =>
        settings.TestObjects.NamePrefix + suffix;

    public static string RandomPassword(int len = 24) => PasswordMeetingPolicy("LDA", len);

    /// <summary>
    /// Length comes from the local minimum. Four character classes are always present,
    /// and the account name is not embedded, so a domain password filter accepts it.
    /// </summary>
    public static string PasswordMeetingPolicy(string accountName, int? forceLength = null)
    {
        var len = forceLength ?? Math.Clamp(Math.Max(LocalMinPasswordLength() + 4, 20), 8, 120);
        const string upper = "ABCDEFGHJKLMNPQRSTUVWXYZ";
        const string lower = "abcdefghijkmnopqrstuvwxyz";
        const string digits = "23456789";
        const string symbols = "!@#$%";
        var all = upper + lower + digits + symbols;
        var chars = new char[len];
        chars[0] = upper[Random.Shared.Next(upper.Length)];
        chars[1] = lower[Random.Shared.Next(lower.Length)];
        chars[2] = digits[Random.Shared.Next(digits.Length)];
        chars[3] = symbols[Random.Shared.Next(symbols.Length)];
        for (var i = 4; i < len; i++)
            chars[i] = all[Random.Shared.Next(all.Length)];
        for (var i = chars.Length - 1; i > 0; i--)
        {
            var j = Random.Shared.Next(i + 1);
            (chars[i], chars[j]) = (chars[j], chars[i]);
        }
        var pass = new string(chars);
        if (accountName.Length >= 3 && pass.Contains(accountName, StringComparison.OrdinalIgnoreCase))
            return PasswordMeetingPolicy(accountName, forceLength);
        return pass;
    }

    private static int LocalMinPasswordLength()
    {
        var rc = NetUserModalsGet(null, 0, out var buf);
        if (rc != 0 || buf == IntPtr.Zero)
            return 14;
        try
        {
            return (int)Marshal.PtrToStructure<USER_MODALS_INFO_0>(buf).usrmod0_min_passwd_len;
        }
        finally
        {
            NetApiBufferFree(buf);
        }
    }

    /// <summary>Machine name on a member or workgroup. Domain name on a domain controller, where accounts live in AD.</summary>
    public static string AccountDomain =>
        IsDomainController()
            ? (JoinedDomain() ?? Environment.UserDomainName)
            : Environment.MachineName;

    public static (string Name, string Password) CreateLocalUser(GenerationContext ctx, string? name = null)
    {
        name ??= MakeName(ctx.Settings, Random.Shared.Next(10000, 99999).ToString());
        if (name.Length > 20) name = name[..20];
        var pass = PasswordMeetingPolicy(name);
        var info = new USER_INFO_1
        {
            usri1_name = name,
            usri1_password = pass,
            usri1_priv = 1,
            usri1_home_dir = "",
            usri1_comment = "LDA",
            usri1_flags = 0x10201,
            usri1_script_path = ""
        };
        var rc = NetUserAdd(null, 1, ref info, out _);
        if (rc is 1325 or 2244 or 2245)
        {
            pass = PasswordMeetingPolicy(name, 120);
            info.usri1_password = pass;
            info.usri1_flags = 0x201;
            rc = NetUserAdd(null, 1, ref info, out _);
        }
        if (rc != 0)
            throw new InvalidOperationException($"NetUserAdd={rc}. {NetError(rc)}");
        ctx.RegisterRollback(new RollbackAction { Type = "LocalUser", Target = name, Marker = ctx.Marker });
        return (name, pass);
    }

    public static void DeleteLocalUser(string name) => Lda.Core.Accounts.LocalAccountCleanup.Delete(name);

    /// <summary>Exit code for <c>--credcheck</c>: 0 logon ok, 2 rejected, 1 bad arguments.</summary>
    public static int RunCredCheck()
    {
        var user = Environment.GetEnvironmentVariable("LDA_CRED_USER");
        var domain = Environment.GetEnvironmentVariable("LDA_CRED_DOMAIN");
        var pass = Environment.GetEnvironmentVariable("LDA_CRED_PASS");
        if (string.IsNullOrEmpty(user) || pass == null)
            return 1;
        var ok = LogonUser(user, string.IsNullOrEmpty(domain) ? null : domain, pass, 3, 0, out var token);
        if (token != IntPtr.Zero)
            CloseHandle(token);
        return ok ? 0 : 2;
    }

    public static void SetUserDisabled(string name, bool disabled)
    {
        var flags = ReadUserFlags(name);
        flags = disabled ? flags | 0x0002u : flags & ~0x0002u;
        WriteUserFlags(name, flags);
    }

    public static void SetUserComment(string name, string comment)
    {
        var info = new USER_INFO_1007 { usri1007_comment = comment };
        var rc = NetUserSetInfoComment(null, name, 1007, ref info, out _);
        if (rc != 0)
            throw new InvalidOperationException($"NetUserSetInfo comment={rc}");
    }

    public static void ResetUserPassword(string name, string password)
    {
        var info = new USER_INFO_1003 { usri1003_password = password };
        var rc = NetUserSetInfoPassword(null, name, 1003, ref info, out _);
        if (rc != 0)
            throw new InvalidOperationException($"NetUserSetInfo password={rc}");
    }

    public static void UnlockUser(string name)
    {
        WriteUserFlags(name, ReadUserFlags(name) & ~0x0010u);
    }

    public static uint LockoutThreshold()
    {
        var rc = NetUserModalsGet(null, 3, out var buf);
        if (rc != 0 || buf == IntPtr.Zero)
            return 0;
        try
        {
            return Marshal.PtrToStructure<USER_MODALS_INFO_3>(buf).usrmod3_lockout_threshold;
        }
        finally
        {
            NetApiBufferFree(buf);
        }
    }

    public static void TouchPrivilegedPolicy()
    {
        EnablePrivilege("SeSecurityPrivilege");
        var attrs = new LSA_OBJECT_ATTRIBUTES { Length = Marshal.SizeOf<LSA_OBJECT_ATTRIBUTES>() };
        var status = LsaOpenPolicy(IntPtr.Zero, ref attrs, 0x0202, out var handle);
        if (handle != IntPtr.Zero)
            LsaClose(handle);
        if (status != 0 && handle == IntPtr.Zero)
            throw new InvalidOperationException($"LsaOpenPolicy=0x{status:X}");
    }

    public static void RunRestartSession()
    {
        var key = new StringBuilder(64);
        var rc = RmStartSession(out var session, 0, key);
        if (rc != 0)
            throw new InvalidOperationException($"RmStartSession={rc}");
        try { RmEndSession(session); }
        catch { /* end event is best-effort after a successful start */ }
    }

    /// <summary>
    /// Real logon session via CreateProcessWithLogonW, without loading a user profile.
    /// Writes 4624 and, when the process exits, 4634.
    /// </summary>
    private static readonly SemaphoreSlim LogonGate = new(1, 1);

    public static void RunAsUser(string userName, string password)
    {
        if (!LogonGate.Wait(0))
            throw new System.TimeoutException("Другой вход ещё не завершился");

        Exception? error = null;
        var done = new ManualResetEventSlim(false);
        var thread = new Thread(() =>
        {
            try { RunAsUserCore(userName, password); }
            catch (Exception ex) { error = ex; }
            finally
            {
                try { done.Set(); } catch { /* disposed */ }
                try { LogonGate.Release(); } catch { /* already released */ }
            }
        })
        { IsBackground = true };
        try
        {
            thread.Start();
        }
        catch
        {
            LogonGate.Release();
            throw;
        }
        if (!done.Wait(15_000))
            throw new System.TimeoutException("Вход учётной записи не завершился за 15 с");
        if (error != null)
            System.Runtime.ExceptionServices.ExceptionDispatchInfo.Capture(error).Throw();
    }

    private static void RunAsUserCore(string userName, string password)
    {
        var si = new STARTUPINFO { cb = Marshal.SizeOf<STARTUPINFO>() };
        var cmd = new StringBuilder("cmd.exe /c exit 0", 512);
        var ok = CreateProcessWithLogonW(
            userName,
            AccountDomain,
            password,
            0,
            null,
            cmd,
            0x08000000, // CREATE_NO_WINDOW
            IntPtr.Zero,
            Environment.SystemDirectory,
            ref si,
            out var pi);
        if (!ok)
            throw new InvalidOperationException($"CreateProcessWithLogonW failed: {Marshal.GetLastWin32Error()}");
        try
        {
            WaitForSingleObject(pi.hProcess, 10_000);
        }
        finally
        {
            if (pi.hThread != IntPtr.Zero) CloseHandle(pi.hThread);
            if (pi.hProcess != IntPtr.Zero) CloseHandle(pi.hProcess);
        }
    }

    /// <summary>NTLM credential check against local SAM — event 4776 when Credential Validation is on.</summary>
    public static bool ValidateCredentials(string userName, string password, bool expectFail = false)
    {
        // A second LDA.exe is the WPF window. Starting it from the running lab
        // crashes or replaces the UI. The console lda.exe is safe; otherwise check here.
        var exe = CredentialCheckExe();
        if (exe == null)
            return ValidateCredentialsHere(userName, password, expectFail);

        var psi = new ProcessStartInfo
        {
            FileName = exe,
            Arguments = "--credcheck",
            UseShellExecute = false,
            CreateNoWindow = true
        };
        psi.Environment["LDA_CRED_USER"] = userName;
        psi.Environment["LDA_CRED_DOMAIN"] = AccountDomain;
        psi.Environment["LDA_CRED_PASS"] = password;
        using var process = Process.Start(psi) ?? throw new InvalidOperationException("Не запустилась проверка учётных данных");
        WaitBounded(process, 15_000);
        if (process.ExitCode == 1)
            throw new InvalidOperationException("Проверка учётных данных не получила имя или пароль");
        var ok = process.ExitCode == 0;
        return expectFail ? !ok : ok;
    }

    private static string? CredentialCheckExe()
    {
        var self = Environment.ProcessPath;
        if (string.IsNullOrEmpty(self))
            return null;
        var dir = Path.GetDirectoryName(self);
        if (!string.IsNullOrEmpty(dir))
        {
            var cli = Path.Combine(dir, "cli", "lda.exe");
            if (File.Exists(cli))
                return cli;
        }
        if (Path.GetFileName(self).Equals("lda.exe", StringComparison.Ordinal))
            return self;
        return null;
    }

    private static bool ValidateCredentialsHere(string userName, string password, bool expectFail)
    {
        var ok = LogonUser(userName, AccountDomain, password, 3 /* NETWORK */, 0, out var token);
        if (token != IntPtr.Zero)
            CloseHandle(token);
        return expectFail ? !ok : ok;
    }

    public static void ChangeOwnPassword(string userName, string oldPassword, string newPassword)
    {
        using (SuspendLocalMinPasswordAge())
        {
            var domain = IsDomainController() ? null : Environment.MachineName;
            var rc = NetUserChangePassword(domain, userName, oldPassword, newPassword);
            if (rc != 0)
                throw new InvalidOperationException($"NetUserChangePassword={rc}. {NetError(rc)}");
        }
    }

    public static void AddToNewLocalGroup(GenerationContext ctx, string userName)
    {
        var group = MakeName(ctx.Settings, "g" + Random.Shared.Next(1000, 9999));
        var info = new LOCALGROUP_INFO_1 { lgrpi1_name = group, lgrpi1_comment = "LDA" };
        var add = NetLocalGroupAdd(null, 1, ref info, out _);
        if (add != 0)
            throw new InvalidOperationException($"NetLocalGroupAdd={add}");
        ctx.RegisterRollback(new RollbackAction { Type = "LocalGroup", Target = group, Marker = ctx.Marker });

        var member = new LOCALGROUP_MEMBERS_INFO_3
        {
            lgrmi3_domainandname = AccountDomain + "\\" + userName
        };
        var mem = NetLocalGroupAddMembers(null, group, 3, ref member, 1);
        if (mem != 0)
            throw new InvalidOperationException($"NetLocalGroupAddMembers={mem}");
    }

    public static void AddToWellKnownGroup(string userName, string sid, bool remove)
    {
        var group = new SecurityIdentifier(sid).Translate(typeof(NTAccount)).Value;
        var slash = group.LastIndexOf('\\');
        if (slash >= 0) group = group[(slash + 1)..];
        var member = new LOCALGROUP_MEMBERS_INFO_3
        {
            lgrmi3_domainandname = AccountDomain + "\\" + userName
        };
        var rc = remove
            ? NetLocalGroupDelMembers(null, group, 3, ref member, 1)
            : NetLocalGroupAddMembers(null, group, 3, ref member, 1);
        if (rc != 0 && !(remove && rc == 1377))
            throw new InvalidOperationException($"{(remove ? "Del" : "Add")}Members {group}={rc}");
    }

    public static string FindSvcExe()
    {
        var exeDir = Path.GetDirectoryName(Environment.ProcessPath) ?? AppContext.BaseDirectory;
        var names = new[]
        {
            Path.Combine(exeDir, "svc", "Lda.Svc.exe"),
            Path.Combine(exeDir, "Lda.Svc.exe"),
            Path.Combine(AppContext.BaseDirectory, "svc", "Lda.Svc.exe"),
            Path.Combine(AppContext.BaseDirectory, "Lda.Svc.exe"),
            Path.Combine(Lda.Core.LdaPaths.Root, "publish", "svc", "Lda.Svc.exe"),
            Path.Combine(Lda.Core.LdaPaths.Root, "src", "Lda.Svc", "bin", "Release", "net8.0-windows", "Lda.Svc.exe"),
            Path.Combine(Lda.Core.LdaPaths.Root, "src", "Lda.Svc", "bin", "Release", "net8.0-windows", "win-x64", "Lda.Svc.exe")
        };
        string? best = null;
        var bestTime = DateTime.MinValue;
        foreach (var n in names)
        {
            if (!File.Exists(n)) continue;
            var t = File.GetLastWriteTimeUtc(n);
            if (best == null || t >= bestTime)
            {
                best = n;
                bestTime = t;
            }
        }
        if (best == null)
            throw new FileNotFoundException("Lda.Svc.exe не найден рядом с LDA.exe");
        return best;
    }

    public static string CreateScheduledTask(GenerationContext ctx, string? name = null)
    {
        name ??= MakeName(ctx.Settings, "Task_" + Random.Shared.Next(1000, 9999));
        Run("schtasks.exe", $"/Create /TN \"{name}\" /TR \"cmd.exe /c exit 0\" /SC ONCE /ST 23:59 /F");
        ctx.RegisterRollback(new RollbackAction { Type = "ScheduledTask", Target = name, Marker = ctx.Marker });
        return name;
    }

    public static string CreateService(GenerationContext ctx, string? name = null, string? binPath = null, string? extraArgs = null)
    {
        name ??= MakeName(ctx.Settings, "Svc" + Random.Shared.Next(1000, 9999)).Replace("_", "");
        if (name.Length > 20) name = name[..20];
        var bin = binPath ?? ctx.Settings.TestObjects.ServiceBinPath;
        var image = bin.EndsWith("Lda.Svc.exe", StringComparison.OrdinalIgnoreCase)
            ? $"\\\"{bin}\\\" {name}" + (string.IsNullOrWhiteSpace(extraArgs) ? "" : " " + extraArgs)
            : bin;
        var code = Run("sc.exe", $"create \"{name}\" binPath= \"{image}\" start= demand");
        if (code != 0)
            throw new InvalidOperationException($"sc create завершился с кодом {code}");
        ctx.RegisterRollback(new RollbackAction { Type = "Service", Target = name, Marker = ctx.Marker });
        return name;
    }

    public static void StartStopService(string name, bool requireRunning = false)
    {
        using var sc = new ServiceController(name);
        if (sc.Status == ServiceControllerStatus.Stopped)
        {
            try
            {
                sc.Start();
                sc.WaitForStatus(ServiceControllerStatus.Running, TimeSpan.FromSeconds(20));
            }
            catch (Exception ex)
            {
                if (requireRunning)
                    throw new InvalidOperationException($"Служба {name} не перешла в Running: {ex.Message}");
            }
        }
        sc.Refresh();
        if (requireRunning && sc.Status != ServiceControllerStatus.Running)
            throw new InvalidOperationException($"Служба {name} в состоянии {sc.Status}");
        if (requireRunning && IsWorkstation())
        {
            // Desktop Windows does not write 7036 for service state changes. Record the
            // transition we just performed through the Service Control Manager source.
            WriteScmState(name, "running");
        }
        try
        {
            if (sc.Status != ServiceControllerStatus.Stopped)
            {
                sc.Stop();
                sc.WaitForStatus(ServiceControllerStatus.Stopped, TimeSpan.FromSeconds(10));
                if (requireRunning && IsWorkstation())
                    WriteScmState(name, "stopped");
            }
        }
        catch { }
    }

    public static bool IsWorkstation()
    {
        using var key = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Control\ProductOptions");
        return !string.Equals(key?.GetValue("ProductType") as string, "ServerNT", StringComparison.OrdinalIgnoreCase);
    }

    public static void WriteScmState(string serviceName, string state)
    {
        var handle = RegisterEventSource(null, "Service Control Manager");
        if (handle == IntPtr.Zero)
            throw new InvalidOperationException($"RegisterEventSource: {Marshal.GetLastWin32Error()}");
        try
        {
            var inserts = new[] { serviceName, state };
            if (!ReportEvent(handle, 4, 0, 7036, IntPtr.Zero, 2, 0, inserts, IntPtr.Zero))
                throw new InvalidOperationException($"ReportEvent 7036: {Marshal.GetLastWin32Error()}");
        }
        finally
        {
            DeregisterEventSource(handle);
        }
    }

    public static string CreateFirewallRule(GenerationContext ctx, string? name = null)
    {
        name ??= MakeName(ctx.Settings, "FW_" + Random.Shared.Next(1000, 9999));
        Run("netsh.exe", $"advfirewall firewall add rule name=\"{name}\" dir=in action=allow protocol=TCP localport=65530");
        ctx.RegisterRollback(new RollbackAction { Type = "FirewallRule", Target = name, Marker = ctx.Marker });
        return name;
    }

    public static bool SysmonPresent()
    {
        try
        {
            return ServiceController.GetServices().Any(s =>
                s.ServiceName.Equals("Sysmon64", StringComparison.OrdinalIgnoreCase) ||
                s.ServiceName.Equals("Sysmon", StringComparison.OrdinalIgnoreCase));
        }
        catch { return false; }
    }

    public static int Run(string file, string args, int timeoutMs = 60_000) =>
        Execute(file, args, timeoutMs, capture: false).Code;

    public static string Capture(string file, string args, int timeoutMs = 30_000)
    {
        var (_, stdout, stderr) = Execute(file, args, timeoutMs, capture: true);
        return (stdout + "\n" + stderr).Trim();
    }

    public static int RunPowerShell(string script, int timeoutMs = 90_000)
    {
        var path = Path.Combine(Path.GetTempPath(), "lda-" + Guid.NewGuid().ToString("N") + ".ps1");
        File.WriteAllText(path, script, Encoding.UTF8);
        try
        {
            return Run("powershell.exe", $"-NoProfile -NonInteractive -ExecutionPolicy Bypass -File \"{path}\"", timeoutMs);
        }
        finally
        {
            try { File.Delete(path); } catch { /* temp script */ }
        }
    }

    private static (int Code, string Stdout, string Stderr) Execute(string file, string args, int timeoutMs, bool capture)
    {
        var psi = new ProcessStartInfo
        {
            FileName = ResolveTool(file),
            Arguments = args,
            UseShellExecute = false,
            RedirectStandardOutput = capture,
            RedirectStandardError = capture,
            CreateNoWindow = true
        };
        var p = Process.Start(psi) ?? throw new InvalidOperationException($"Cannot start {file}");
        Task<string>? stdout = null;
        Task<string>? stderr = null;
        if (capture)
        {
            stdout = p.StandardOutput.ReadToEndAsync();
            stderr = p.StandardError.ReadToEndAsync();
        }
        var code = WaitBounded(p, timeoutMs);
        var outText = "";
        var errText = "";
        if (capture && stdout != null && stderr != null && Task.WhenAll(stdout, stderr).Wait(2_000))
        {
            outText = stdout.Result;
            errText = stderr.Result;
        }
        return (code, outText, errText);
    }

    private static int WaitBounded(Process p, int timeoutMs)
    {
        var until = Environment.TickCount64 + timeoutMs;
        while (Environment.TickCount64 < until)
        {
            if (GetExitCodeProcess(p.Handle, out var code) && code != 259)
                return unchecked((int)code);
            Thread.Sleep(200);
        }
        try { TerminateProcess(p.Handle, 1); } catch { /* already gone */ }
        throw new System.TimeoutException("Процесс не завершился за отведённое время");
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetExitCodeProcess(IntPtr process, out uint exitCode);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool TerminateProcess(IntPtr process, uint exitCode);

    public static IDisposable ShortenPipeTimeout(int milliseconds) => new PipeTimeoutScope(milliseconds);

    public static int QueryServicePid(string name)
    {
        var text = Capture("sc.exe", $"queryex \"{name}\"");
        foreach (var line in text.Split('\n'))
        {
            var t = line.Trim();
            if (!t.Contains("PID", StringComparison.OrdinalIgnoreCase) &&
                !t.Contains("процесс", StringComparison.OrdinalIgnoreCase))
                continue;
            var parts = t.Split(':');
            if (parts.Length >= 2 && int.TryParse(parts[^1].Trim(), out var pid))
                return pid;
        }
        return 0;
    }

    public static void KillServiceProcess(string name)
    {
        var pid = QueryServicePid(name);
        if (pid <= 4)
            throw new InvalidOperationException($"Не найден процесс службы {name}");
        using var proc = Process.GetProcessById(pid);
        var image = proc.ProcessName;
        if (image.Equals("LDA", StringComparison.OrdinalIgnoreCase)
            || image.Equals("lda", StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException($"Служба {name} указывает на процесс лаборатории");
        proc.Kill(entireProcessTree: false);
        proc.WaitForExit(10_000);
    }

    public static void WriteUnexpectedShutdown()
    {
        var handle = RegisterEventSource(null, "EventLog");
        if (handle == IntPtr.Zero)
            throw new InvalidOperationException($"RegisterEventSource EventLog: {Marshal.GetLastWin32Error()}");
        try
        {
            var now = DateTime.Now;
            var inserts = new[] { now.ToString("HH:mm:ss"), now.ToString("dd.MM.yyyy") };
            if (!ReportEvent(handle, 1, 0, 6008, IntPtr.Zero, 2, 0, inserts, IntPtr.Zero))
                throw new InvalidOperationException($"ReportEvent 6008: {Marshal.GetLastWin32Error()}");
        }
        finally
        {
            DeregisterEventSource(handle);
        }
    }

    public static bool IsDomainController()
    {
        using var key = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Control\ProductOptions");
        return string.Equals(key?.GetValue("ProductType") as string, "LanmanNT", StringComparison.OrdinalIgnoreCase);
    }

    public static string? JoinedDomain()
    {
        if (NetGetJoinInformation(null, out var buf, out var status) != 0 || buf == IntPtr.Zero)
            return null;
        try
        {
            return status == 3 ? Marshal.PtrToStringUni(buf) : null;
        }
        finally
        {
            NetApiBufferFree(buf);
        }
    }

    public static void FailKerberosPreAuth(string domain, string user)
    {
        var ok = LogonUser(user, domain, "Wrong!Kerberos1", 3, 3, out var token);
        if (ok && token != IntPtr.Zero)
            CloseHandle(token);
    }

    public static bool TryDisconnectForeignSession(out string detail)
    {
        var current = CurrentSessionId();
        foreach (var s in EnumerateSessions())
        {
            if (s.Id == 0 || s.Id == current || s.State != 0) continue;
            if (!WTSDisconnectSession(IntPtr.Zero, s.Id, true))
            {
                detail = $"WTSDisconnectSession {s.Id}: {Marshal.GetLastWin32Error()}";
                return false;
            }
            detail = $"Отключена чужая сессия {s.Id} ({s.Name})";
            return true;
        }
        detail = "Нет чужой активной сессии. Текущий рабочий стол не отключается.";
        return false;
    }

    public static bool TryReconnectForeignSession(out string detail)
    {
        var current = CurrentSessionId();
        var console = WTSGetActiveConsoleSessionId();
        if (current == console)
        {
            detail = "Переподключение чужой сессии на консоль переключило бы этот рабочий стол.";
            return false;
        }
        foreach (var s in EnumerateSessions())
        {
            if (s.Id == 0 || s.Id == current || s.State != 4) continue;
            if (!WTSConnectSession(IntPtr.Zero, s.Id, console, null, true))
            {
                detail = $"WTSConnectSession {s.Id}: {Marshal.GetLastWin32Error()}";
                return false;
            }
            detail = $"Чужая сессия {s.Id} подключена к консоли";
            return true;
        }
        detail = "Нет отключённой чужой сессии.";
        return false;
    }

    private static int CurrentSessionId() =>
        ProcessIdToSessionId((uint)Environment.ProcessId, out var id) ? (int)id : -1;

    private static List<(int Id, int State, string Name)> EnumerateSessions()
    {
        var list = new List<(int, int, string)>();
        if (!WTSEnumerateSessions(IntPtr.Zero, 0, 1, out var ptr, out var count) || ptr == IntPtr.Zero)
            return list;
        try
        {
            var size = Marshal.SizeOf<WTS_SESSION_INFO>();
            for (var i = 0; i < count; i++)
            {
                var info = Marshal.PtrToStructure<WTS_SESSION_INFO>(ptr + i * size);
                var name = info.WinStationName == IntPtr.Zero ? "" : Marshal.PtrToStringUni(info.WinStationName) ?? "";
                list.Add((info.SessionId, info.State, name));
            }
        }
        finally
        {
            WTSFreeMemory(ptr);
        }
        return list;
    }

    private sealed class PipeTimeoutScope : IDisposable
    {
        private readonly object? _previous;
        private readonly bool _existed;

        public PipeTimeoutScope(int milliseconds)
        {
            using var key = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Control", writable: true)
                ?? throw new InvalidOperationException("Нет ключа ServicesPipeTimeout");
            _previous = key.GetValue("ServicesPipeTimeout");
            _existed = _previous != null;
            key.SetValue("ServicesPipeTimeout", milliseconds, RegistryValueKind.DWord);
        }

        public void Dispose()
        {
            using var key = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Control", writable: true);
            if (key == null) return;
            if (!_existed) key.DeleteValue("ServicesPipeTimeout", throwOnMissingValue: false);
            else if (_previous != null) key.SetValue("ServicesPipeTimeout", _previous);
        }
    }

    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern bool LogonUser(string lpszUsername, string? lpszDomain, string lpszPassword,
        int dwLogonType, int dwLogonProvider, out IntPtr phToken);

    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern bool CreateProcessWithLogonW(
        string user, string domain, string password, int logonFlags,
        string? application, StringBuilder commandLine, int creationFlags, IntPtr env, string? cwd,
        ref STARTUPINFO si, out PROCESS_INFORMATION pi);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern uint WaitForSingleObject(IntPtr handle, uint ms);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool CloseHandle(IntPtr hObject);

    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr RegisterEventSource(string? server, string source);

    [DllImport("advapi32.dll", SetLastError = true)]
    private static extern bool DeregisterEventSource(IntPtr handle);

    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool ReportEvent(
        IntPtr handle, ushort type, ushort category, uint eventId, IntPtr userSid,
        ushort numStrings, uint dataSize,
        [MarshalAs(UnmanagedType.LPArray, ArraySubType = UnmanagedType.LPWStr)] string[] strings,
        IntPtr rawData);

    private static string NetError(int rc) => rc switch
    {
        5 => "Доступ запрещён локальной или доменной политикой.",
        1325 => "Пароль не проходит ограничения политики.",
        2224 => "Учётная запись уже существует.",
        2244 => "Пароль повторяет один из предыдущих.",
        2245 => "Пароль слишком короткий для политики.",
        2246 => "Минимальный срок действия пароля ещё не прошёл.",
        _ => "Код NetAPI."
    };

    private static IDisposable SuspendLocalMinPasswordAge()
    {
        if (IsDomainController())
            return EmptyScope.Instance;
        var rc = NetUserModalsGet(null, 0, out var buf);
        if (rc != 0 || buf == IntPtr.Zero)
            return EmptyScope.Instance;
        USER_MODALS_INFO_0 current;
        try
        {
            current = Marshal.PtrToStructure<USER_MODALS_INFO_0>(buf);
        }
        finally
        {
            NetApiBufferFree(buf);
        }
        if (current.usrmod0_min_passwd_age == 0)
            return EmptyScope.Instance;
        var relaxed = current;
        relaxed.usrmod0_min_passwd_age = 0;
        if (NetUserModalsSet(null, 0, ref relaxed, out _) != 0)
            return EmptyScope.Instance;
        return new RestoreMinPasswordAge(current);
    }

    private sealed class EmptyScope : IDisposable
    {
        public static readonly EmptyScope Instance = new();
        public void Dispose() { }
    }

    private sealed class RestoreMinPasswordAge : IDisposable
    {
        private readonly USER_MODALS_INFO_0 _original;
        public RestoreMinPasswordAge(USER_MODALS_INFO_0 original) => _original = original;
        public void Dispose()
        {
            var copy = _original;
            NetUserModalsSet(null, 0, ref copy, out _);
        }
    }

    private static string ResolveTool(string file)
    {
        if (file.Equals("powershell.exe", StringComparison.OrdinalIgnoreCase))
        {
            var ps = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
            if (File.Exists(ps)) return ps;
        }
        if (Path.IsPathRooted(file)) return file;
        var full = Path.Combine(Environment.SystemDirectory, file);
        return File.Exists(full) ? full : file;
    }

    private static uint ReadUserFlags(string name)
    {
        var rc = NetUserGetInfo(null, name, 1, out var buf);
        if (rc != 0 || buf == IntPtr.Zero)
            throw new InvalidOperationException($"NetUserGetInfo={rc}");
        try
        {
            return Marshal.PtrToStructure<USER_INFO_1>(buf).usri1_flags;
        }
        finally
        {
            NetApiBufferFree(buf);
        }
    }

    private static void WriteUserFlags(string name, uint flags)
    {
        var info = new USER_INFO_1008 { usri1008_flags = flags };
        var rc = NetUserSetInfoFlags(null, name, 1008, ref info, out _);
        if (rc != 0)
            throw new InvalidOperationException($"NetUserSetInfo flags={rc}");
    }

    private static void EnablePrivilege(string privilege)
    {
        if (!OpenProcessToken(Process.GetCurrentProcess().Handle, 0x28, out var token))
            throw new InvalidOperationException($"OpenProcessToken: {Marshal.GetLastWin32Error()}");
        try
        {
            if (!LookupPrivilegeValue(null, privilege, out var luid))
                throw new InvalidOperationException($"LookupPrivilegeValue {privilege}: {Marshal.GetLastWin32Error()}");
            var tp = new TOKEN_PRIVILEGES
            {
                Count = 1,
                Luid = luid,
                Attr = 0x2
            };
            if (!AdjustTokenPrivileges(token, false, ref tp, 0, IntPtr.Zero, IntPtr.Zero))
                throw new InvalidOperationException($"AdjustTokenPrivileges: {Marshal.GetLastWin32Error()}");
        }
        finally
        {
            CloseHandle(token);
        }
    }

    [DllImport("netapi32.dll", CharSet = CharSet.Unicode)]
    private static extern int NetUserAdd(string? server, int level, ref USER_INFO_1 buf, out int parm);

    [DllImport("netapi32.dll", CharSet = CharSet.Unicode)]
    private static extern int NetUserGetInfo(string? server, string user, int level, out IntPtr buf);

    [DllImport("netapi32.dll", CharSet = CharSet.Unicode, EntryPoint = "NetUserSetInfo")]
    private static extern int NetUserSetInfoFlags(string? server, string user, int level, ref USER_INFO_1008 buf, out int parm);

    [DllImport("netapi32.dll", CharSet = CharSet.Unicode, EntryPoint = "NetUserSetInfo")]
    private static extern int NetUserSetInfoComment(string? server, string user, int level, ref USER_INFO_1007 buf, out int parm);

    [DllImport("netapi32.dll", CharSet = CharSet.Unicode, EntryPoint = "NetUserSetInfo")]
    private static extern int NetUserSetInfoPassword(string? server, string user, int level, ref USER_INFO_1003 buf, out int parm);

    [DllImport("netapi32.dll", CharSet = CharSet.Unicode)]
    private static extern int NetUserModalsGet(string? server, int level, out IntPtr buf);

    [DllImport("netapi32.dll", CharSet = CharSet.Unicode)]
    private static extern int NetUserModalsSet(string? server, int level, ref USER_MODALS_INFO_0 buf, out int parm);

    [StructLayout(LayoutKind.Sequential)]
    private struct USER_MODALS_INFO_0
    {
        public uint usrmod0_min_passwd_len;
        public uint usrmod0_max_passwd_age;
        public uint usrmod0_min_passwd_age;
        public uint usrmod0_force_logoff;
        public uint usrmod0_password_hist_len;
    }

    [DllImport("advapi32.dll", SetLastError = true)]
    private static extern bool OpenProcessToken(IntPtr process, uint access, out IntPtr token);

    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool LookupPrivilegeValue(string? system, string name, out LUID luid);

    [DllImport("advapi32.dll", SetLastError = true)]
    private static extern bool AdjustTokenPrivileges(IntPtr token, bool disableAll, ref TOKEN_PRIVILEGES state, int len, IntPtr prev, IntPtr retLen);

    [DllImport("advapi32.dll")]
    private static extern uint LsaOpenPolicy(IntPtr system, ref LSA_OBJECT_ATTRIBUTES attributes, uint access, out IntPtr handle);

    [DllImport("advapi32.dll")]
    private static extern uint LsaClose(IntPtr handle);

    [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)]
    private static extern int RmStartSession(out uint session, uint reserved, StringBuilder sessionKey);

    [DllImport("rstrtmgr.dll")]
    private static extern int RmEndSession(uint session);

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct USER_INFO_1
    {
        public string usri1_name;
        public string usri1_password;
        public uint usri1_password_age;
        public uint usri1_priv;
        public string usri1_home_dir;
        public string usri1_comment;
        public uint usri1_flags;
        public string usri1_script_path;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct USER_INFO_1008
    {
        public uint usri1008_flags;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct USER_INFO_1007
    {
        public string usri1007_comment;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct USER_INFO_1003
    {
        public string usri1003_password;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct USER_MODALS_INFO_3
    {
        public uint usrmod3_lockout_duration;
        public uint usrmod3_lockout_observation_window;
        public uint usrmod3_lockout_threshold;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct LUID
    {
        public uint Low;
        public int High;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct TOKEN_PRIVILEGES
    {
        public uint Count;
        public LUID Luid;
        public uint Attr;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct LSA_OBJECT_ATTRIBUTES
    {
        public int Length;
        public IntPtr RootDirectory;
        public IntPtr ObjectName;
        public uint Attributes;
        public IntPtr SecurityDescriptor;
        public IntPtr SecurityQualityOfService;
    }

    [DllImport("netapi32.dll", CharSet = CharSet.Unicode)]
    private static extern int NetGetJoinInformation(string? server, out IntPtr name, out int status);

    [DllImport("netapi32.dll")]
    private static extern int NetApiBufferFree(IntPtr buffer);

    [DllImport("netapi32.dll", CharSet = CharSet.Unicode)]
    private static extern int NetUserChangePassword(string? domain, string user, string oldPassword, string newPassword);

    [DllImport("wtsapi32.dll", SetLastError = true)]
    private static extern bool WTSEnumerateSessions(IntPtr server, int reserved, int version, out IntPtr sessionInfo, out int count);

    [DllImport("wtsapi32.dll")]
    private static extern void WTSFreeMemory(IntPtr memory);

    [DllImport("wtsapi32.dll", SetLastError = true)]
    private static extern bool WTSDisconnectSession(IntPtr server, int sessionId, bool wait);

    [DllImport("wtsapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern bool WTSConnectSession(IntPtr server, int logonId, int targetLogonId, string? password, bool wait);

    [DllImport("kernel32.dll")]
    private static extern int WTSGetActiveConsoleSessionId();

    [DllImport("kernel32.dll")]
    private static extern bool ProcessIdToSessionId(uint processId, out uint sessionId);

    [StructLayout(LayoutKind.Sequential)]
    private struct WTS_SESSION_INFO
    {
        public int SessionId;
        public IntPtr WinStationName;
        public int State;
    }

    [DllImport("netapi32.dll", CharSet = CharSet.Unicode)]
    private static extern int NetLocalGroupAdd(string? server, int level, ref LOCALGROUP_INFO_1 buf, out int parmErr);

    [DllImport("netapi32.dll", CharSet = CharSet.Unicode)]
    private static extern int NetLocalGroupAddMembers(string? server, string group, int level, ref LOCALGROUP_MEMBERS_INFO_3 buf, int total);

    [DllImport("netapi32.dll", CharSet = CharSet.Unicode)]
    private static extern int NetLocalGroupDelMembers(string? server, string group, int level, ref LOCALGROUP_MEMBERS_INFO_3 buf, int total);

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct LOCALGROUP_INFO_1
    {
        public string lgrpi1_name;
        public string lgrpi1_comment;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct LOCALGROUP_MEMBERS_INFO_3
    {
        public string lgrmi3_domainandname;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct STARTUPINFO
    {
        public int cb;
        public string? lpReserved;
        public string? lpDesktop;
        public string? lpTitle;
        public int dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars, dwFillAttribute, dwFlags;
        public short wShowWindow, cbReserved2;
        public IntPtr lpReserved2, hStdInput, hStdOutput, hStdError;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct PROCESS_INFORMATION
    {
        public IntPtr hProcess, hThread;
        public int dwProcessId, dwThreadId;
    }
}

internal abstract class SimpleGenerator : IEventGenerator
{
    public abstract string CatalogKey { get; }
    public abstract Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default);

    protected static GeneratorResult Ok(string message, string? marker = null) => new()
    {
        Success = true,
        Status = GenerationStatus.Generated,
        Message = message,
        Marker = marker
    };

    protected static GeneratorResult Skip(string message, string? error = null) => new()
    {
        Success = false,
        Status = GenerationStatus.Skipped,
        Message = message,
        Error = error
    };

    protected static GeneratorResult Manual(string message) => new()
    {
        Success = false,
        Status = GenerationStatus.ManualRequired,
        Message = message,
        Error = "MANUAL"
    };
}
