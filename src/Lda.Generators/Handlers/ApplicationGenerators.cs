using System.Diagnostics;
using Lda.Core.Models;
using Lda.Generators.Helpers;

namespace Lda.Generators.Handlers;

public static class ApplicationGenerators
{
    public static IEnumerable<IEventGenerator> All { get; } = new IEventGenerator[]
    {
        new AppInfo1(),
        new RestartManager10000(),
        new RestartManager10001()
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

    private sealed class RestartManager10000 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-RestartManager:10000";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            NativeHelpers.RunRestartSession();
            return Task.FromResult(Ok("Restart Manager session started"));
        }
    }

    private sealed class RestartManager10001 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-RestartManager:10001";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            NativeHelpers.RunRestartSession();
            return Task.FromResult(Ok("Restart Manager session ended"));
        }
    }
}
