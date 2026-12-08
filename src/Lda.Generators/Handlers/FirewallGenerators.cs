using Lda.Core.Models;
using Lda.Generators.Helpers;

namespace Lda.Generators.Handlers;

public static class FirewallGenerators
{
    public static IEnumerable<IEventGenerator> All { get; } = new IEventGenerator[]
    {
        new FwAdd4946(),
        new FwMod4947(),
        new FwDel4948()
    };

    private sealed class FwAdd4946 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4946";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var name = NativeHelpers.CreateFirewallRule(context);
            return Task.FromResult(Ok($"FW rule add {name}", name));
        }
    }

    private sealed class FwMod4947 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4947";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var name = NativeHelpers.CreateFirewallRule(context);
            NativeHelpers.Run("netsh.exe", $"advfirewall firewall set rule name=\"{name}\" new localport=65529");
            return Task.FromResult(Ok($"FW rule modify {name}", name));
        }
    }

    private sealed class FwDel4948 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4948";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var name = NativeHelpers.MakeName(context.Settings, "FWDel" + Random.Shared.Next(1000, 9999));
            NativeHelpers.Run("netsh.exe", $"advfirewall firewall add rule name=\"{name}\" dir=in action=allow protocol=TCP localport=65528");
            NativeHelpers.Run("netsh.exe", $"advfirewall firewall delete rule name=\"{name}\"");
            return Task.FromResult(Ok($"FW rule delete {name}", name));
        }
    }
}
