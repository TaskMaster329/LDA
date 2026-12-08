using System.Diagnostics;
using Lda.Core.Models;
using Lda.Generators.Helpers;

namespace Lda.Generators.Handlers;

public static class ProcessGenerators
{
    public static IEnumerable<IEventGenerator> All { get; } = new IEventGenerator[]
    {
        new ProcessCreate4688(),
        new ProcessExit4689()
    };

    private sealed class ProcessCreate4688 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4688";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            using var p = Process.Start(new ProcessStartInfo
            {
                FileName = Path.Combine(Environment.SystemDirectory, "cmd.exe"),
                Arguments = "/c echo LDA && exit 0",
                UseShellExecute = false,
                CreateNoWindow = true
            });
            p?.WaitForExit(10_000);
            return Task.FromResult(Ok("Process create 4688", context.Marker));
        }
    }

    private sealed class ProcessExit4689 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4689";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            using var p = Process.Start(new ProcessStartInfo
            {
                FileName = Path.Combine(Environment.SystemDirectory, "cmd.exe"),
                Arguments = "/c exit 0",
                UseShellExecute = false,
                CreateNoWindow = true
            });
            p?.WaitForExit(10_000);
            return Task.FromResult(Ok("Process exit 4689", context.Marker));
        }
    }
}
