using Lda.Core.Models;
using Lda.Generators.Helpers;

namespace Lda.Generators.Handlers;

public static class ObjectAccessGenerators
{
    public static IEnumerable<IEventGenerator> All { get; } = new IEventGenerator[]
    {
        new ObjectHandle4656(),
        new PrivService4673(),
        new PrivObject4674()
    };

    private sealed class ObjectHandle4656 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4656";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var path = Path.Combine(context.StateDir, $"obj_{context.Marker}.txt");
            Directory.CreateDirectory(context.StateDir);
            File.WriteAllText(path, "LDA object access");
            context.RegisterRollback(new RollbackAction { Type = "File", Target = path, Marker = context.Marker });
            // Touch file to generate handle activity under File System audit
            using (var fs = File.Open(path, FileMode.Open, FileAccess.ReadWrite, FileShare.None))
            {
                fs.WriteByte(0x4C);
            }
            return Task.FromResult(Ok("Object handle 4656", path));
        }
    }

    private sealed class PrivService4673 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4673";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            // Opening a privileged local resource / service control can emit 4673 with Sensitive Privilege Use
            var name = NativeHelpers.CreateService(context);
            NativeHelpers.StartStopService(name);
            return Task.FromResult(Ok($"Privileged service call via {name}", name));
        }
    }

    private sealed class PrivObject4674 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4674";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            NativeHelpers.TouchPrivilegedPolicy();
            return Task.FromResult(Ok("LSA policy opened with SeSecurityPrivilege"));
        }
    }
}
