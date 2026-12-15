using System.Diagnostics;
using System.Text.Json;

namespace Lda.Core.Audit;

public sealed class AuditManager
{
    private static readonly Dictionary<string, string> SubcategoryGuids = new(StringComparer.OrdinalIgnoreCase)
    {
        ["Security State Change"] = "{0CCE9210-69AE-11D9-BED3-505054503030}",
        ["Security System Extension"] = "{0CCE9211-69AE-11D9-BED3-505054503030}",
        ["Logon"] = "{0CCE9215-69AE-11D9-BED3-505054503030}",
        ["Logoff"] = "{0CCE9216-69AE-11D9-BED3-505054503030}",
        ["Account Lockout"] = "{0CCE9217-69AE-11D9-BED3-505054503030}",
        ["Special Logon"] = "{0CCE921B-69AE-11D9-BED3-505054503030}",
        ["File System"] = "{0CCE921D-69AE-11D9-BED3-505054503030}",
        ["Handle Manipulation"] = "{0CCE9223-69AE-11D9-BED3-505054503030}",
        ["Other Object Access Events"] = "{0CCE9227-69AE-11D9-BED3-505054503030}",
        ["Sensitive Privilege Use"] = "{0CCE9228-69AE-11D9-BED3-505054503030}",
        ["Process Creation"] = "{0CCE922B-69AE-11D9-BED3-505054503030}",
        ["Process Termination"] = "{0CCE922C-69AE-11D9-BED3-505054503030}",
        ["Audit Policy Change"] = "{0CCE922F-69AE-11D9-BED3-505054503030}",
        ["Filtering Platform Policy Change"] = "{0CCE9233-69AE-11D9-BED3-505054503030}",
        ["Other Policy Change Events"] = "{0CCE9234-69AE-11D9-BED3-505054503030}",
        ["User Account Management"] = "{0CCE9235-69AE-11D9-BED3-505054503030}",
        ["Computer Account Management"] = "{0CCE9236-69AE-11D9-BED3-505054503030}",
        ["Security Group Management"] = "{0CCE9237-69AE-11D9-BED3-505054503030}",
        ["Credential Validation"] = "{0CCE923F-69AE-11D9-BED3-505054503030}",
        ["Kerberos Authentication Service"] = "{0CCE9242-69AE-11D9-BED3-505054503030}",
        ["Other Logon/Logoff Events"] = "{0CCE921C-69AE-11D9-BED3-505054503030}",
    };

    private static readonly Dictionary<string, string> CategoryGuids = new(StringComparer.OrdinalIgnoreCase)
    {
        ["Process Creation"] = "{6997984C-797A-11D9-BED3-505054503030}",
        ["Process Termination"] = "{6997984C-797A-11D9-BED3-505054503030}",
        ["Logon"] = "{69979849-797A-11D9-BED3-505054503030}",
        ["Logoff"] = "{69979849-797A-11D9-BED3-505054503030}",
        ["Account Lockout"] = "{69979849-797A-11D9-BED3-505054503030}",
        ["Special Logon"] = "{69979849-797A-11D9-BED3-505054503030}",
        ["File System"] = "{6997984A-797A-11D9-BED3-505054503030}",
        ["Handle Manipulation"] = "{6997984A-797A-11D9-BED3-505054503030}",
        ["Other Object Access Events"] = "{6997984A-797A-11D9-BED3-505054503030}",
        ["Sensitive Privilege Use"] = "{6997984B-797A-11D9-BED3-505054503030}",
        ["Security State Change"] = "{69979848-797A-11D9-BED3-505054503030}",
        ["Security System Extension"] = "{69979848-797A-11D9-BED3-505054503030}",
        ["Audit Policy Change"] = "{6997984D-797A-11D9-BED3-505054503030}",
        ["Filtering Platform Policy Change"] = "{6997984D-797A-11D9-BED3-505054503030}",
        ["Other Policy Change Events"] = "{6997984D-797A-11D9-BED3-505054503030}",
        ["User Account Management"] = "{6997984E-797A-11D9-BED3-505054503030}",
        ["Computer Account Management"] = "{6997984E-797A-11D9-BED3-505054503030}",
        ["Security Group Management"] = "{6997984E-797A-11D9-BED3-505054503030}",
        ["Credential Validation"] = "{69979850-797A-11D9-BED3-505054503030}",
        ["Kerberos Authentication Service"] = "{69979850-797A-11D9-BED3-505054503030}",
        ["Other Logon/Logoff Events"] = "{69979849-797A-11D9-BED3-505054503030}",
    };

    private readonly HashSet<string> _enabledCache = new(StringComparer.OrdinalIgnoreCase);
    private readonly object _gate = new();

    public void PrepareBatch(IEnumerable<string> subcategories, string batchId)
    {
        if (!LdaPaths.IsAdmin()) return;
        EnsureAdvancedOverride(batchId);
        EnsureSecurityLogWritable(batchId);
        var unique = subcategories.Where(s => !string.IsNullOrWhiteSpace(s)).Distinct(StringComparer.OrdinalIgnoreCase).ToList();
        SaveSnapshot(batchId, unique);
        foreach (var s in unique)
        {
            try { EnableSubcategory(s); }
            catch (Exception ex) { LdaLog.Warn($"Audit enable skipped '{s}': {ex.Message}", "Audit", batchId); }
        }
        Thread.Sleep(250);
        LdaLog.Info($"Batch audit ready: {unique.Count} subcategories", "Audit", batchId);
    }

    public void RestoreBatch(string batchId)
    {
        var path = Path.Combine(LdaPaths.ExecutionStateDir(batchId), "audit-snapshot.json");
        if (!File.Exists(path)) return;
        try
        {
            using var doc = JsonDocument.Parse(File.ReadAllText(path));
            if (!doc.RootElement.TryGetProperty("Subcategories", out var arr)) return;
            foreach (var item in arr.EnumerateArray())
            {
                var guid = item.TryGetProperty("Guid", out var g) ? g.GetString() : null;
                if (string.IsNullOrEmpty(guid)) continue;
                var setting = item.TryGetProperty("Setting", out var s) ? s.GetString() : null;
                var success = item.TryGetProperty("Success", out var successEl) && successEl.ValueKind == JsonValueKind.True
                    || (setting is not null && (setting.Contains("Success", StringComparison.OrdinalIgnoreCase) || setting.Contains("Успех")));
                var failure = item.TryGetProperty("Failure", out var failureEl) && failureEl.ValueKind == JsonValueKind.True;
                RunAuditPol($"/set /subcategory:{guid} /success:{(success ? "enable" : "disable")} /failure:{(failure ? "enable" : "disable")}");
            }
            _enabledCache.Clear();
            LdaLog.Info("Batch audit policy restored", "Audit", batchId);
        }
        catch (Exception ex)
        {
            LdaLog.Warn($"Batch audit restore: {ex.Message}", "Audit", batchId);
        }
    }

    public void EnableSubcategory(string subcategory)
    {
        lock (_gate)
        {
            if (!SubcategoryGuids.TryGetValue(subcategory, out var guid))
                guid = subcategory;
            if (!_enabledCache.Add(guid)) return;

            if (CategoryGuids.TryGetValue(subcategory, out var cat))
            {
                if (_enabledCache.Add("CAT:" + cat))
                    RunAuditPol($"/set /category:{cat} /success:enable /failure:enable");
            }
            RunAuditPol($"/set /subcategory:{guid} /success:enable /failure:enable");
            LdaLog.Info($"Audit enabled: {subcategory} via {guid}", "Audit");
        }
    }

    private void SaveSnapshot(string batchId, List<string> subs)
    {
        var items = new List<object>();
        foreach (var s in subs)
        {
            var guid = SubcategoryGuids.TryGetValue(s, out var g) ? g : s;
            var output = RunAuditPol($"/get /subcategory:{guid}");
            var success = output.Contains("Success", StringComparison.OrdinalIgnoreCase) || output.Contains("Успех", StringComparison.OrdinalIgnoreCase);
            var failure = output.Contains("Failure", StringComparison.OrdinalIgnoreCase) || output.Contains("Отказ", StringComparison.OrdinalIgnoreCase);
            var setting = success && failure ? "Success and Failure"
                : success ? "Success"
                : failure ? "Failure"
                : "No Auditing";
            items.Add(new { Subcategory = s, Guid = guid, Setting = setting, Success = success, Failure = failure });
        }
        var payload = new { CapturedAt = DateTimeOffset.Now.ToString("o"), ExecutionId = batchId, Subcategories = items };
        var path = Path.Combine(LdaPaths.ExecutionStateDir(batchId), "audit-snapshot.json");
        File.WriteAllText(path, JsonSerializer.Serialize(payload, new JsonSerializerOptions { WriteIndented = true }));
    }

    private static void EnsureAdvancedOverride(string executionId)
    {
        const string keyPath = @"SYSTEM\CurrentControlSet\Control\Lsa";
        using var key = Microsoft.Win32.Registry.LocalMachine.OpenSubKey(keyPath, writable: true);
        if (key == null) return;
        var cur = key.GetValue("SCENoApplyLegacyAuditPolicy");
        if (cur is int i && i == 1) return;
        key.SetValue("SCENoApplyLegacyAuditPolicy", 1, Microsoft.Win32.RegistryValueKind.DWord);
        LdaLog.Info("Enabled SCENoApplyLegacyAuditPolicy=1", "Audit", executionId);
    }

    private static void EnsureSecurityLogWritable(string executionId)
    {
        try
        {
            using var log = new System.Diagnostics.EventLog("Security");
            // Best-effort: bump via wevtutil if needed is complex; log mode fix via wevtutil
            RunProcess("wevtutil.exe", "sl Security /retention:false");
        }
        catch (Exception ex)
        {
            LdaLog.Warn($"Security log check: {ex.Message}", "Audit", executionId);
        }
    }

    private static string RunAuditPol(string args) => RunProcess("auditpol.exe", args);

    private static string RunProcess(string file, string args)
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
        using var p = Process.Start(psi) ?? throw new InvalidOperationException($"Failed to start {file}");
        var stdout = p.StandardOutput.ReadToEnd();
        var stderr = p.StandardError.ReadToEnd();
        p.WaitForExit(120_000);
        return (stdout + "\n" + stderr).Trim();
    }
}
