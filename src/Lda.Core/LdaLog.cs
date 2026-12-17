namespace Lda.Core;

public static class LdaLog
{
    private static readonly object Gate = new();
    private static readonly Queue<string> Recent = new();

    public static event Action<string>? LineWritten;

    public static string CurrentFile =>
        Path.Combine(LdaPaths.LogsDir, $"lda_{DateTime.Now:yyyyMMdd}.log");

    public static IReadOnlyList<string> Snapshot()
    {
        lock (Gate)
            return Recent.ToArray();
    }

    public static void Write(string level, string message, string category = "Core", string? executionId = null)
    {
        var id = string.IsNullOrWhiteSpace(executionId) ? "" : " " + executionId;
        var line = $"{DateTimeOffset.Now:yyyy-MM-dd HH:mm:ss.fff} {level,-5} {category}{id} {message}";
        lock (Gate)
        {
            Recent.Enqueue(line);
            while (Recent.Count > 400)
                Recent.Dequeue();
            try
            {
                File.AppendAllText(CurrentFile, line + Environment.NewLine);
            }
            catch
            {
                // A full disk or a locked file must not stop the batch.
            }
        }

        try
        {
            if (level is "ERROR" or "WARN")
                Console.Error.WriteLine(line);
            else
                Console.WriteLine(line);
            LineWritten?.Invoke(line);
        }
        catch
        {
            // A listener must not break the caller.
        }
    }

    public static void Info(string message, string category = "Core", string? executionId = null) =>
        Write("INFO", message, category, executionId);

    public static void Warn(string message, string category = "Core", string? executionId = null) =>
        Write("WARN", message, category, executionId);

    public static void Error(string message, string category = "Core", string? executionId = null) =>
        Write("ERROR", message, category, executionId);
}
