using System.Diagnostics.Eventing.Reader;
using Lda.Core.Models;

namespace Lda.Core.Verify;

public sealed class EventVerifier
{
    public long GetWatermark(string channel, int eventId)
    {
        long mark = 0;
        Within(TimeSpan.FromSeconds(4), () =>
        {
            try
            {
                var query = new EventLogQuery(channel, PathType.LogName, $"*[System[(EventID={eventId})]]")
                {
                    ReverseDirection = true
                };
                using var reader = new EventLogReader(query);
                if (reader.ReadEvent() is EventRecord rec)
                    mark = rec.RecordId ?? 0;
            }
            catch { /* empty log ok */ }
        });
        return mark;
    }

    public Task<(bool Found, long? RecordId)> WaitForEventAsync(
        CatalogEvent evt,
        long watermark,
        DateTimeOffset notBefore,
        VerifierSettings settings,
        CancellationToken ct = default)
    {
        ct.ThrowIfCancellationRequested();
        long? hit = null;
        var scanned = Within(TimeSpan.FromSeconds(4), () =>
            hit = FindNewer(evt.Channel, evt.EventId, watermark, notBefore, settings.MaxEventsToScan));
        if (!scanned || hit == null)
            return Task.FromResult<(bool, long?)>((false, null));
        return Task.FromResult<(bool, long?)>((true, hit));
    }

    private static bool Within(TimeSpan limit, Action body)
    {
        var done = new ManualResetEventSlim(false);
        var thread = new Thread(() =>
        {
            try { body(); }
            catch (Exception ex) { LdaLog.Warn($"Verify scan failed: {ex.Message}", "Verifier"); }
            finally { try { done.Set(); } catch { /* disposed */ } }
        })
        { IsBackground = true };
        thread.Start();
        return done.Wait(limit);
    }

    private static long? FindNewer(string channel, int eventId, long watermark, DateTimeOffset notBefore, int maxScan)
    {
        var query = new EventLogQuery(channel, PathType.LogName, $"*[System[(EventID={eventId})]]")
        {
            ReverseDirection = true
        };
        using var reader = new EventLogReader(query);
        for (var i = 0; i < maxScan; i++)
        {
            using var rec = reader.ReadEvent();
            if (rec == null) break;
            var rid = rec.RecordId ?? 0;
            if (rid <= watermark) break;
            if (rec.TimeCreated.HasValue && rec.TimeCreated.Value.ToUniversalTime() + TimeSpan.FromSeconds(2) < notBefore.UtcDateTime)
                continue;
            return rid;
        }
        return null;
    }
}
