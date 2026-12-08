using System.Diagnostics;
using Lda.Core.Models;
using Lda.Generators.Helpers;

namespace Lda.Generators.Handlers;

public static class ApplicationGenerators
{
    public static IEnumerable<IEventGenerator> All { get; } = new IEventGenerator[]
    {
        new AppInfo1()
    };

    private sealed class AppInfo1 : SimpleGenerator
    {
        public override string CatalogKey => "Application:1";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            const string source = "LDA";
            if (!EventLog.SourceExists(source))
            {
                try { EventLog.CreateEventSource(source, "Application"); }
                catch { /* may need reboot for source; still try write */ }
            }
            try
            {
                EventLog.WriteEntry(source, "LDA native Application event", EventLogEntryType.Information, 1);
                return Task.FromResult(Ok("Application info write"));
            }
            catch (Exception ex)
            {
                return Task.FromResult(Skip($"Application write failed: {ex.Message}"));
            }
        }
    }
}
