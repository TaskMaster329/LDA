using Lda.Core.Models;
using Lda.Generators.Helpers;

namespace Lda.Generators.Handlers;

public static class ServiceGenerators
{
    public static IEnumerable<IEventGenerator> All { get; } = new IEventGenerator[]
    {
        new SvcInstall7045(),
        new SvcInstall4697(),
        new SvcState7036(),
        new SvcFail7000(),
        new SvcErr7023()
    };

    private sealed class SvcInstall7045 : SimpleGenerator
    {
        public override string CatalogKey => "Service Control Manager:7045";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var name = NativeHelpers.CreateService(context);
            return Task.FromResult(Ok($"Service installed {name}", name));
        }
    }

    private sealed class SvcInstall4697 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4697";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var name = NativeHelpers.CreateService(context);
            return Task.FromResult(Ok($"Service installed (Security) {name}", name));
        }
    }

    private sealed class SvcState7036 : SimpleGenerator
    {
        public override string CatalogKey => "Service Control Manager:7036";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var name = NativeHelpers.CreateService(context, binPath: NativeHelpers.FindSvcExe());
            NativeHelpers.StartStopService(name, requireRunning: true);
            return Task.FromResult(Ok($"Service state change {name}", name));
        }
    }

    private sealed class SvcFail7000 : SimpleGenerator
    {
        public override string CatalogKey => "Service Control Manager:7000";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var name = NativeHelpers.MakeName(context.Settings, "Bad" + Random.Shared.Next(1000, 9999)).Replace("_", "");
            if (name.Length > 20) name = name[..20];
            NativeHelpers.Run("sc.exe", $"create \"{name}\" binPath= \"C:\\Windows\\System32\\missing_lda.exe\" start= demand");
            context.RegisterRollback(new RollbackAction { Type = "Service", Target = name, Marker = context.Marker });
            NativeHelpers.Run("sc.exe", $"start \"{name}\"");
            return Task.FromResult(Ok($"Service start fail {name}", name));
        }
    }

    private sealed class SvcErr7023 : SimpleGenerator
    {
        public override string CatalogKey => "Service Control Manager:7023";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var name = NativeHelpers.CreateService(context);
            NativeHelpers.StartStopService(name);
            return Task.FromResult(Ok($"Service terminate demo {name}", name));
        }
    }
}
