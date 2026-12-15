using System.Text.Json;
using Lda.Core.Models;

namespace Lda.Core.Catalog;

public sealed class CatalogService
{
    private static readonly JsonSerializerOptions JsonOpts = new()
    {
        PropertyNameCaseInsensitive = true,
        ReadCommentHandling = JsonCommentHandling.Skip,
        AllowTrailingCommas = true
    };

    private List<CatalogEvent>? _cache;
    private LdaSettings? _settings;

    public IReadOnlyList<CatalogEvent> GetEvents(bool reload = false)
    {
        if (_cache != null && !reload) return _cache;
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var list = new List<CatalogEvent>();
        foreach (var name in new[] { "events.json", "events-extra.json" })
        {
            var path = Path.Combine(LdaPaths.CatalogDir, name);
            if (!File.Exists(path)) continue;
            var doc = JsonSerializer.Deserialize<CatalogDocument>(File.ReadAllText(path), JsonOpts);
            if (doc?.Events == null) continue;
            foreach (var e in doc.Events)
            {
                if (string.IsNullOrWhiteSpace(e.CatalogKey) || !seen.Add(e.CatalogKey)) continue;
                PromoteSafeStatuses(e);
                list.Add(e);
            }
        }
        _cache = list;
        LdaLog.Info($"Catalog loaded: {list.Count} events", "Catalog");
        return _cache;
    }

    public CatalogEvent? GetByKey(string catalogKey) =>
        GetEvents().FirstOrDefault(e => e.CatalogKey.Equals(catalogKey, StringComparison.OrdinalIgnoreCase));

    public IEnumerable<CatalogEvent> ResolveKeys(IEnumerable<string> keys)
    {
        foreach (var k in keys)
        {
            var e = GetByKey(k);
            if (e != null) yield return e;
            else LdaLog.Warn($"Unknown CatalogKey: {k}", "Catalog");
        }
    }

    public LdaSettings GetSettings(bool reload = false)
    {
        if (_settings != null && !reload) return _settings;
        var path = Path.Combine(LdaPaths.CatalogDir, "settings.json");
        if (File.Exists(path))
        {
            try
            {
                _settings = JsonSerializer.Deserialize<LdaSettings>(File.ReadAllText(path), JsonOpts) ?? new LdaSettings();
            }
            catch
            {
                _settings = new LdaSettings();
            }
        }
        else _settings = new LdaSettings();
        _settings.Version = LdaPaths.GetVersion();
        _settings.DisplayName = "LDA";
        return _settings;
    }

    /// <summary>
    /// Promote safe CONDITIONAL entries that native runtime can reliably generate.
    /// </summary>
    private static void PromoteSafeStatuses(CatalogEvent e)
    {
        switch (e.CatalogKey)
        {
            case "EventLog:6008":
                e.SupportStatus = "SUPPORTED";
                e.RequiresConfirmation = false;
                e.Rollback = "NOT_REQUIRED";
                e.Limitations = "Пишется в журнал System через источник EventLog. Питание не отключается.";
                e.PlannedActions = "ReportEvent 6008 с текущими временем и датой.";
                return;
            case "Service Control Manager:7009":
            case "Service Control Manager:7011":
            case "Service Control Manager:7023":
            case "Service Control Manager:7031":
            case "Service Control Manager:7034":
                e.SupportStatus = "SUPPORTED";
                e.RequiresConfirmation = false;
                e.Rollback = "REVERSIBLE";
                e.Limitations = "Только временная служба LDA. Системные службы не останавливаются и не завершаются.";
                return;
            case "Microsoft-Windows-Security-Auditing:4949":
                e.SupportStatus = "CONDITIONAL";
                e.RequiresConfirmation = true;
                e.Limitations = "Сначала экспорт правил. Сброс выполняется только с подтверждением и сразу восстанавливается импортом.";
                e.PlannedActions = "netsh advfirewall export, reset, import.";
                return;
            case "Microsoft-Windows-Security-Auditing:4950":
            case "Microsoft-Windows-Security-Auditing:4956":
            case "Microsoft-Windows-Security-Auditing:4957":
            case "Microsoft-Windows-Security-Auditing:4958":
                e.SupportStatus = "SUPPORTED";
                e.RequiresConfirmation = false;
                e.Rollback = "REVERSIBLE";
                return;
            case "Microsoft-Windows-Security-Auditing:4778":
            case "Microsoft-Windows-Security-Auditing:4779":
                e.SupportStatus = "CONDITIONAL";
                e.RequiresConfirmation = false;
                e.Limitations = "Отключается или переподключается только чужая сессия. Текущий рабочий стол не переключается.";
                return;
            case "Microsoft-Windows-Security-Auditing:4740":
                e.SupportStatus = "CONDITIONAL";
                e.RequiresConfirmation = false;
                e.Limitations = "Блокируется только временная учётная запись, и только если порог блокировки уже включён. Политика домена не меняется.";
                return;
            case "Microsoft-Windows-Security-Auditing:4728":
            case "Microsoft-Windows-Security-Auditing:4771":
            case "Microsoft-Windows-Security-Auditing:4741":
            case "Microsoft-Windows-Security-Auditing:4756":
                e.SupportStatus = "CONDITIONAL";
                e.RequiresConfirmation = false;
                e.Limitations = "Событие пишет контроллер домена. На рабочей группе запись в Security не подделывается.";
                return;
            case "Microsoft-Windows-Security-Auditing:4819":
                e.SupportStatus = "CONDITIONAL";
                e.RequiresConfirmation = false;
                e.Limitations = "Нужна уже настроенная Central Access Policy. Политика не подделывается.";
                return;
            case "Microsoft-Windows-Security-Auditing:6145":
                e.SupportStatus = "CONDITIONAL";
                e.RequiresConfirmation = false;
                e.Limitations = "В локальный шаблон добавляется неразрешимое имя, затем снимок прав восстанавливается.";
                e.PlannedActions = "Ошибочная обработка локальной политики безопасности и немедленный откат.";
                return;
        }

        // Sysmon: treat as SUPPORTED when component present (checked at runtime); keep CONDITIONAL in catalog text unless listed.
        if (e.Provider.Contains("Sysmon", StringComparison.OrdinalIgnoreCase) &&
            e.SupportStatus == "CONDITIONAL" &&
            e.EventId is 1 or 3 or 5 or 7 or 11 or 12 or 13 or 15 or 17 or 18 or 22 or 23)
        {
            // runtime availability still gates execution
            return;
        }

        if (e.Provider.Equals("MsiInstaller", StringComparison.OrdinalIgnoreCase)
            && e.EventId is 1033 or 1034 or 1040 or 1042 or 11707 or 11728)
        {
            e.SupportStatus = "SUPPORTED";
            e.RequiresConfirmation = false;
            e.Limitations = "Ставится собственный пакет LDA Lab (реестр HKLM\\Software\\LDALab) и удаляется при откате.";
            return;
        }

        if (e.SupportStatus != "CONDITIONAL") return;

        // Safe native promotions when audit + controlled objects exist
        var safeKeys = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
        {
            "Microsoft-Windows-Security-Auditing:4656",
            "Microsoft-Windows-Security-Auditing:4673",
            "Microsoft-Windows-Security-Auditing:4719",
            "Service Control Manager:7000",
            "Service Control Manager:7023",
            "Service Control Manager:7036"
        };
        if (safeKeys.Contains(e.CatalogKey))
        {
            e.SupportStatus = "SUPPORTED";
            if (e.Rollback is "NOT_REQUIRED" or "")
                e.Rollback = "REVERSIBLE";
        }
    }
}
