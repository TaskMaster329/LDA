using System.Diagnostics;
using System.ServiceProcess;
using System.Text.Json;
using Lda.Core.Accounts;
using Lda.Core.Models;
using Microsoft.Win32;

namespace Lda.Core.Rollback;

public sealed class RollbackManager
{
    private readonly object _gate = new();

    public void NewJournal(string executionId)
    {
        var path = JournalPath(executionId);
        var payload = new { ExecutionId = executionId, Actions = new List<RollbackAction>() };
        File.WriteAllText(path, JsonSerializer.Serialize(payload, new JsonSerializerOptions { WriteIndented = true }));
    }

    public void Register(string executionId, RollbackAction action)
    {
        lock (_gate)
        {
            var path = JournalPath(executionId);
            if (!File.Exists(path)) NewJournal(executionId);
            using var doc = JsonDocument.Parse(File.ReadAllText(path));
            var actions = new List<RollbackAction>();
            if (doc.RootElement.TryGetProperty("Actions", out var arr))
            {
                foreach (var a in arr.EnumerateArray())
                {
                    actions.Add(JsonSerializer.Deserialize<RollbackAction>(a.GetRawText())!);
                }
            }
            actions.Add(action);
            var payload = new { ExecutionId = executionId, Actions = actions };
            File.WriteAllText(path, JsonSerializer.Serialize(payload, new JsonSerializerOptions { WriteIndented = true }));
        }
    }

    public string Execute(string executionId)
    {
        var path = JournalPath(executionId);
        if (!File.Exists(path)) return "NOT_REQUIRED";
        List<RollbackAction> actions;
        try
        {
            using var doc = JsonDocument.Parse(File.ReadAllText(path));
            actions = doc.RootElement.GetProperty("Actions").EnumerateArray()
                .Select(a => JsonSerializer.Deserialize<RollbackAction>(a.GetRawText())!)
                .ToList();
        }
        catch
        {
            return "ROLLBACK_FAILED";
        }

        if (actions.Count == 0) return "NOT_REQUIRED";
        var failed = false;
        for (var i = actions.Count - 1; i >= 0; i--)
        {
            try { Apply(actions[i]); }
            catch (Exception ex)
            {
                failed = true;
                LdaLog.Warn($"Rollback {actions[i].Type}/{actions[i].Target}: {ex.Message}", "Rollback", executionId);
            }
        }
        return failed ? "ROLLBACK_FAILED" : "ROLLED_BACK";
    }

    private static void Apply(RollbackAction a)
    {
        switch (a.Type)
        {
            case "LocalUser":
                LocalAccountCleanup.Delete(a.Target);
                break;
            case "LocalGroup":
                NetLocalGroupDel(null, a.Target);
                break;
            case "File":
                if (File.Exists(a.Target)) File.Delete(a.Target);
                break;
            case "Service":
                try
                {
                    using var sc = new ServiceController(a.Target);
                    if (sc.Status != ServiceControllerStatus.Stopped)
                    {
                        sc.Stop();
                        sc.WaitForStatus(ServiceControllerStatus.Stopped, TimeSpan.FromSeconds(15));
                    }
                }
                catch { /* ignore */ }
                Run("sc.exe", $"delete \"{a.Target}\"");
                break;
            case "ScheduledTask":
                Run("schtasks.exe", $"/Delete /TN \"{a.Target}\" /F");
                break;
            case "FirewallRule":
                Run("netsh.exe", $"advfirewall firewall delete rule name=\"{a.Target}\"");
                break;
            case "FirewallPolicy":
                if (File.Exists(a.Target))
                    Run("netsh.exe", $"advfirewall import \"{a.Target}\"");
                break;
            case "Msi":
                var spec = a.Target.StartsWith('{') ? a.Target : $"\"{a.Target}\"";
                Run("msiexec.exe", $"/x {spec} /qn /norestart");
                break;
            case "RegistryValue":
                if (a.Data.TryGetValue("ValueName", out var vn) && vn != null)
                {
                    using var key = Registry.LocalMachine.OpenSubKey(a.Target.Replace("HKLM:\\", "").Replace("HKLM:", ""), true)
                                   ?? Registry.CurrentUser.OpenSubKey(a.Target.Replace("HKCU:\\", "").Replace("HKCU:", ""), true);
                    key?.DeleteValue(vn, throwOnMissingValue: false);
                }
                break;
            default:
                break;
        }
    }

    private static string JournalPath(string executionId) =>
        Path.Combine(LdaPaths.ExecutionStateDir(executionId), "rollback.json");

    private static void Run(string file, string args)
    {
        var psi = new ProcessStartInfo
        {
            FileName = Path.Combine(Environment.SystemDirectory, file.Contains('\\') ? file : file),
            Arguments = args,
            UseShellExecute = false,
            CreateNoWindow = true
        };
        if (!file.Contains('\\'))
            psi.FileName = Path.Combine(Environment.SystemDirectory, file);
        var p = Process.Start(psi);
        if (p == null) return;
        // WaitForExit can sit forever on msiexec even after the client process is gone.
        WaitBounded(p, 20_000);
    }

    private static void WaitBounded(Process p, int timeoutMs)
    {
        var until = Environment.TickCount64 + timeoutMs;
        while (Environment.TickCount64 < until)
        {
            if (GetExitCodeProcess(p.Handle, out var code) && code != 259)
                return;
            Thread.Sleep(200);
        }
        try { TerminateProcess(p.Handle, 1); } catch { /* already gone */ }
    }

    [System.Runtime.InteropServices.DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetExitCodeProcess(IntPtr process, out uint exitCode);

    [System.Runtime.InteropServices.DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool TerminateProcess(IntPtr process, uint exitCode);

    [System.Runtime.InteropServices.DllImport("netapi32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode)]
    private static extern int NetLocalGroupDel(string? server, string group);
}
