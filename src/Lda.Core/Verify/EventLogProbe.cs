using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;

namespace Lda.Core.Verify;

/// <summary>
/// Reads one event through wevtutil and kills that process if it does not return.
/// EventLogReader.ReadEvent cannot be cancelled and has taken the lab process down.
/// </summary>
public static class EventLogProbe
{
    public static bool TryReadLatest(string channel, int eventId, out long recordId, out DateTimeOffset? created)
    {
        recordId = 0;
        created = null;
        var text = Query(channel, eventId, TimeSpan.FromSeconds(4));
        if (string.IsNullOrEmpty(text))
            return false;

        var id = Regex.Match(text, @"<EventRecordID>(\d+)</EventRecordID>");
        if (!id.Success || !long.TryParse(id.Groups[1].Value, out recordId))
            return false;

        var time = Regex.Match(text, @"SystemTime='([^']+)'");
        if (time.Success && DateTimeOffset.TryParse(time.Groups[1].Value, out var parsed))
            created = parsed;
        return true;
    }

    private static string? Query(string channel, int eventId, TimeSpan limit)
    {
        var psi = new ProcessStartInfo
        {
            FileName = Path.Combine(Environment.SystemDirectory, "wevtutil.exe"),
            Arguments = $"qe \"{channel}\" /q:\"*[System[(EventID={eventId})]]\" /c:1 /rd:true /f:xml",
            UseShellExecute = false,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            CreateNoWindow = true
        };

        Process? process;
        try
        {
            process = Process.Start(psi);
        }
        catch (Exception ex)
        {
            LdaLog.Warn($"wevtutil не запустился: {ex.Message}", "Verifier");
            return null;
        }

        if (process == null)
            return null;

        var stdout = process.StandardOutput.ReadToEndAsync();
        var stderr = process.StandardError.ReadToEndAsync();
        var until = Environment.TickCount64 + (long)limit.TotalMilliseconds;
        var exited = false;
        while (Environment.TickCount64 < until)
        {
            if (GetExitCodeProcess(process.Handle, out var code) && code != 259)
            {
                exited = true;
                break;
            }
            Thread.Sleep(100);
        }

        if (!exited)
        {
            try { TerminateProcess(process.Handle, 1); } catch { /* already gone */ }
            LdaLog.Warn($"Проверка журнала {channel}/{eventId} не ответила за 4 с", "Verifier");
            return null;
        }

        if (!Task.WhenAll(stdout, stderr).Wait(1000))
            return null;
        return stdout.IsCompletedSuccessfully ? stdout.Result : null;
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetExitCodeProcess(IntPtr process, out uint exitCode);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool TerminateProcess(IntPtr process, uint exitCode);
}
