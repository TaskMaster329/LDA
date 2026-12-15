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

    public static string RandomPassword(int len = 24)
    {
        const string chars = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#$%";
        return new string(Enumerable.Range(0, len).Select(_ => chars[Random.Shared.Next(chars.Length)]).ToArray());
    }

    public static (string Name, string Password) CreateLocalUser(GenerationContext ctx, string? name = null)
    {
        name ??= MakeName(ctx.Settings, Random.Shared.Next(10000, 99999).ToString());
        var pass = "Lda" + RandomPassword(16) + "a1!";
        var code = Run("net.exe", $"user \"{name}\" \"{pass}\" /add /y");
        if (code != 0)
            throw new InvalidOperationException($"net user /add завершился с кодом {code}");
        ctx.RegisterRollback(new RollbackAction { Type = "LocalUser", Target = name, Marker = ctx.Marker });
        return (name, pass);
    }

    public static void DeleteLocalUser(string name) => Run("net.exe", $"user \"{name}\" /delete");

    /// <summary>
    /// Real logon session via CreateProcessWithLogonW. Writes 4624 and, when the process exits, 4634.
    /// </summary>
    public static void RunAsUser(string userName, string password)
    {
        var si = new STARTUPINFO { cb = Marshal.SizeOf<STARTUPINFO>() };
        var cmd = new StringBuilder("cmd.exe /c exit 0", 512);
        var ok = CreateProcessWithLogonW(
            userName,
            Environment.MachineName,
            password,
            1, // LOGON_WITH_PROFILE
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
            WaitForSingleObject(pi.hProcess, 20_000);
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
        var ok = LogonUser(userName, Environment.MachineName, password, 3 /* NETWORK */, 0, out var token);
        if (ok)
        {
            CloseHandle(token);
            return !expectFail;
        }
        return expectFail;
    }

    public static void ChangeOwnPassword(string userName, string oldPassword, string newPassword)
    {
        var rc = NetUserChangePassword(Environment.MachineName, userName, oldPassword, newPassword);
        if (rc != 0)
            throw new InvalidOperationException($"NetUserChangePassword={rc}");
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
            lgrmi3_domainandname = Environment.MachineName + "\\" + userName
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
            lgrmi3_domainandname = Environment.MachineName + "\\" + userName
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
            Path.Combine(Lda.Core.LdaPaths.Root, "src", "Lda.Svc", "bin", "Release", "net8.0-windows", "win-x64", "Lda.Svc.exe")
        };
        foreach (var n in names)
        {
            if (File.Exists(n)) return n;
        }
        throw new FileNotFoundException("Lda.Svc.exe не найден рядом с LDA.exe");
    }

    public static string CreateScheduledTask(GenerationContext ctx, string? name = null)
    {
        name ??= MakeName(ctx.Settings, "Task_" + Random.Shared.Next(1000, 9999));
        Run("schtasks.exe", $"/Create /TN \"{name}\" /TR \"cmd.exe /c exit 0\" /SC ONCE /ST 23:59 /F");
        ctx.RegisterRollback(new RollbackAction { Type = "ScheduledTask", Target = name, Marker = ctx.Marker });
        return name;
    }

    public static string CreateService(GenerationContext ctx, string? name = null, string? binPath = null)
    {
        name ??= MakeName(ctx.Settings, "Svc" + Random.Shared.Next(1000, 9999)).Replace("_", "");
        if (name.Length > 20) name = name[..20];
        var bin = binPath ?? ctx.Settings.TestObjects.ServiceBinPath;
        var image = bin.EndsWith("Lda.Svc.exe", StringComparison.OrdinalIgnoreCase)
            ? $"\\\"{bin}\\\" {name}"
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

    public static int Run(string file, string args)
    {
        var psi = new ProcessStartInfo
        {
            FileName = Path.Combine(Environment.SystemDirectory, file),
            Arguments = args,
            UseShellExecute = false,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            CreateNoWindow = true
        };
        using var p = Process.Start(psi) ?? throw new InvalidOperationException($"Cannot start {file}");
        p.WaitForExit(60_000);
        return p.ExitCode;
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

    [DllImport("netapi32.dll", CharSet = CharSet.Unicode)]
    private static extern int NetUserChangePassword(string domain, string user, string oldPassword, string newPassword);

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
