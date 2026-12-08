namespace Lda.Core;

public static class LdaPaths
{
    private static string? _root;

    public static string Root
    {
        get
        {
            if (!string.IsNullOrEmpty(_root)) return _root!;
            var dir = AppContext.BaseDirectory;
            // Prefer repo layout: .../src/Lda.*/bin/... -> walk up to find catalog/
            var probe = new DirectoryInfo(dir);
            for (var i = 0; i < 8 && probe != null; i++, probe = probe.Parent)
            {
                var catalog = Path.Combine(probe.FullName, "catalog", "events.json");
                if (File.Exists(catalog))
                {
                    _root = probe.FullName;
                    return _root;
                }
            }
            _root = dir;
            return _root;
        }
    }

    public static void SetRoot(string path) => _root = path;

    public static string CatalogDir => Path.Combine(Root, "catalog");
    public static string LogsDir => Ensure(Path.Combine(Root, "Logs"));
    public static string ReportsDir => Ensure(Path.Combine(Root, "Reports"));
    public static string StateDir => Ensure(Path.Combine(Root, "State", "executions"));
    public static string VersionFile => Path.Combine(Root, "VERSION");

    public static string GetVersion()
    {
        if (File.Exists(VersionFile))
            return File.ReadAllText(VersionFile).Trim();
        return "1.4.0";
    }

    public static string NewExecutionId()
    {
        var stamp = DateTime.Now.ToString("yyyyMMddHHmmss");
        var rand = Random.Shared.Next(1000, 9999);
        return $"LDA-{stamp}-{rand}";
    }

    public static string ExecutionStateDir(string executionId) =>
        Ensure(Path.Combine(StateDir, executionId));

    private static string Ensure(string path)
    {
        Directory.CreateDirectory(path);
        return path;
    }

    public static bool IsAdmin()
    {
        using var identity = System.Security.Principal.WindowsIdentity.GetCurrent();
        var principal = new System.Security.Principal.WindowsPrincipal(identity);
        return principal.IsInRole(System.Security.Principal.WindowsBuiltInRole.Administrator);
    }
}
