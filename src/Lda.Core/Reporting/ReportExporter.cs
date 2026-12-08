using System.Text;
using System.Text.Json;
using Lda.Core.Models;

namespace Lda.Core.Reporting;

public sealed class ReportExporter
{
    public string Export(BatchResult batch)
    {
        var stamp = DateTime.Now.ToString("yyyyMMdd_HHmmss");
        var dir = Path.Combine(LdaPaths.ReportsDir, stamp);
        Directory.CreateDirectory(dir);

        var jsonPath = Path.Combine(dir, "report.json");
        File.WriteAllText(jsonPath, JsonSerializer.Serialize(batch, new JsonSerializerOptions { WriteIndented = true }));

        var csv = new StringBuilder();
        csv.AppendLine("CatalogKey,EventId,Provider,GenerationStatus,RollbackStatus,RecordId,Message,Error");
        foreach (var r in batch.Results)
        {
            csv.AppendLine(string.Join(",",
                Csv(r.CatalogKey), r.EventId, Csv(r.Provider), r.GenerationStatus, Csv(r.RollbackStatus),
                r.EventRecordId?.ToString() ?? "", Csv(r.Message), Csv(r.Error)));
        }
        File.WriteAllText(Path.Combine(dir, "report.csv"), csv.ToString(), Encoding.UTF8);

        var txt = new StringBuilder();
        txt.AppendLine("LDA — отчёт о генерации событий Windows");
        txt.AppendLine($"BatchId: {batch.BatchId}");
        txt.AppendLine($"Generated={batch.Generated} Failed={batch.Failed} Skipped={batch.Skipped} RollbackFailed={batch.RollbackFailed}");
        txt.AppendLine();
        foreach (var r in batch.Results)
            txt.AppendLine($"  {r.CatalogKey} [{r.GenerationStatus}] {r.Message}");
        File.WriteAllText(Path.Combine(dir, "report.txt"), txt.ToString(), Encoding.UTF8);

        LdaLog.Info($"Отчёты сохранены: {dir}", "Core");
        return dir;
    }

    private static string Csv(string? v)
    {
        v ??= "";
        if (v.Contains(',') || v.Contains('"') || v.Contains('\n'))
            return "\"" + v.Replace("\"", "\"\"") + "\"";
        return v;
    }
}
