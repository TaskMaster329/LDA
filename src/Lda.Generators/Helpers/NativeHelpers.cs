using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Security;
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
        var pass = RandomPassword(ctx.Settings.TestObjects.PasswordLength);
        Run("net.exe", $"user \"{name}\" \"{pass}\" /add");
        ctx.RegisterRollback(new RollbackAction { Type = "LocalUser", Target = name, Marker = ctx.Marker });
        return (name, pass);
    }

    public static void DeleteLocalUser(string name) => Run("net.exe", $"user \"{name}\" /delete");

    public static bool TryCredentialLogon(string userName, string password, bool expectFail = false)
    {
        try
        {
            var secure = new SecureString();
            foreach (var c in password) secure.AppendChar(c);
            secure.MakeReadOnly();
            if (!LogonUser($"{Environment.MachineName}\\{userName}", null, password,
                    2 /* LOGON32_LOGON_INTERACTIVE */, 0, out var token))
            {
                if (expectFail) return true;
                return false;
            }
            CloseHandle(token);
            return !expectFail || false;
        }
        catch
        {
            return expectFail;
        }
    }

    public static string CreateScheduledTask(GenerationContext ctx, string? name = null)
    {
        name ??= MakeName(ctx.Settings, "Task_" + Random.Shared.Next(1000, 9999));
        Run("schtasks.exe", $"/Create /TN \"{name}\" /TR \"cmd.exe /c exit 0\" /SC ONCE /ST 23:59 /F");
        ctx.RegisterRollback(new RollbackAction { Type = "ScheduledTask", Target = name, Marker = ctx.Marker });
        return name;
    }

    public static string CreateService(GenerationContext ctx, string? name = null)
    {
        name ??= MakeName(ctx.Settings, "Svc" + Random.Shared.Next(1000, 9999)).Replace("_", "");
        if (name.Length > 20) name = name[..20];
        var bin = ctx.Settings.TestObjects.ServiceBinPath;
        Run("sc.exe", $"create \"{name}\" binPath= \"{bin}\" start= demand");
        ctx.RegisterRollback(new RollbackAction { Type = "Service", Target = name, Marker = ctx.Marker });
        return name;
    }

    public static void StartStopService(string name)
    {
        using var sc = new ServiceController(name);
        if (sc.Status == ServiceControllerStatus.Stopped)
        {
            try { sc.Start(); sc.WaitForStatus(ServiceControllerStatus.Running, TimeSpan.FromSeconds(10)); }
            catch { /* expected for some demos */ }
        }
        try
        {
            if (sc.Status != ServiceControllerStatus.Stopped)
            {
                sc.Stop();
                sc.WaitForStatus(ServiceControllerStatus.Stopped, TimeSpan.FromSeconds(10));
            }
        }
        catch { }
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

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool CloseHandle(IntPtr hObject);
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
