using System.Text.Json;

namespace Lda.Core;

public static class LdaLog
{
    public static void Write(string level, string message, string category = "Core", string? executionId = null)
    {
        var entry = new Dictionary<string, object?>
        {
            ["timestamp"] = DateTimeOffset.Now.ToString("o"),
            ["level"] = level,
            ["category"] = category,
            ["message"] = message,
            ["executionId"] = executionId ?? ""
        };
        var line = JsonSerializer.Serialize(entry);
        var file = Path.Combine(LdaPaths.LogsDir, $"lda_{DateTime.Now:yyyyMMdd}.log");
        File.AppendAllText(file, line + Environment.NewLine);
        if (level is "ERROR" or "WARN")
            Console.Error.WriteLine($"LDA {level}: {message}");
        else
            Console.WriteLine($"LDA {level}: {message}");
    }

    public static void Info(string message, string category = "Core", string? executionId = null) =>
        Write("INFO", message, category, executionId);

    public static void Warn(string message, string category = "Core", string? executionId = null) =>
        Write("WARN", message, category, executionId);

    public static void Error(string message, string category = "Core", string? executionId = null) =>
        Write("ERROR", message, category, executionId);
}
