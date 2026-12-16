using Lda.Core.Models;

namespace Lda.Core.Orchestration;

public static class PowerCycleEvents
{
    private static readonly HashSet<string> Deferred = new(StringComparer.OrdinalIgnoreCase)
    {
        "Microsoft-Windows-Security-Auditing:4609",
        "Microsoft-Windows-Kernel-General:12",
        "Microsoft-Windows-Kernel-General:13",
        "User32:1074",
        "EventLog:6005",
        "EventLog:6006",
        "Microsoft-Windows-Security-Auditing:4826"
    };

    private static readonly HashSet<string> Reboot = new(StringComparer.OrdinalIgnoreCase)
    {
        "Microsoft-Windows-Kernel-General:12",
        "Microsoft-Windows-Kernel-General:13",
        "User32:1074",
        "EventLog:6005",
        "Microsoft-Windows-Security-Auditing:4826"
    };

    public static bool IsDeferred(CatalogEvent evt) => Deferred.Contains(evt.CatalogKey);

    public static bool PrefersReboot(CatalogEvent evt) => Reboot.Contains(evt.CatalogKey);
}

public static class PolicyRefreshEvents
{
    private static readonly HashSet<string> Keys = new(StringComparer.OrdinalIgnoreCase)
    {
        "Microsoft-Windows-Security-Auditing:6144",
        "Microsoft-Windows-Security-Auditing:6145",
        "Microsoft-Windows-Security-Auditing:4954",
        "Microsoft-Windows-Security-Auditing:4819"
    };

    public static bool IsRefresh(CatalogEvent evt) => Keys.Contains(evt.CatalogKey);
}
