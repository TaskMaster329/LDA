using Lda.Core.Models;

namespace Lda.Core.Verify;

public sealed class EventVerifier
{
    public long GetWatermark(string channel, int eventId)
    {
        return EventLogProbe.TryReadLatest(channel, eventId, out var recordId, out _)
            ? recordId
            : 0;
    }

    public Task<(bool Found, long? RecordId)> WaitForEventAsync(
        CatalogEvent evt,
        long watermark,
        DateTimeOffset notBefore,
        VerifierSettings settings,
        CancellationToken ct = default)
    {
        ct.ThrowIfCancellationRequested();
        if (!EventLogProbe.TryReadLatest(evt.Channel, evt.EventId, out var recordId, out var created))
            return Task.FromResult<(bool, long?)>((false, null));
        if (recordId <= watermark)
            return Task.FromResult<(bool, long?)>((false, null));
        if (created.HasValue && created.Value.UtcDateTime + TimeSpan.FromSeconds(2) < notBefore.UtcDateTime)
            return Task.FromResult<(bool, long?)>((false, null));
        return Task.FromResult<(bool, long?)>((true, recordId));
    }
}
