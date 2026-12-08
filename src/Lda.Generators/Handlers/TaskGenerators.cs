using Lda.Core.Models;
using Lda.Generators.Helpers;

namespace Lda.Generators.Handlers;

public static class TaskGenerators
{
    public static IEnumerable<IEventGenerator> All { get; } = new IEventGenerator[]
    {
        new TaskCreate4698(),
        new TaskDelete4699(),
        new TaskEnable4700(),
        new TaskDisable4701(),
        new TaskUpdate4702()
    };

    private sealed class TaskCreate4698 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4698";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var name = NativeHelpers.CreateScheduledTask(context);
            return Task.FromResult(Ok($"Created task {name}", name));
        }
    }

    private sealed class TaskDelete4699 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4699";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var name = NativeHelpers.MakeName(context.Settings, "TaskDel" + Random.Shared.Next(1000, 9999));
            NativeHelpers.Run("schtasks.exe", $"/Create /TN \"{name}\" /TR \"cmd.exe /c exit 0\" /SC ONCE /ST 23:59 /F");
            NativeHelpers.Run("schtasks.exe", $"/Delete /TN \"{name}\" /F");
            return Task.FromResult(Ok($"Deleted task {name}", name));
        }
    }

    private sealed class TaskEnable4700 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4700";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var name = NativeHelpers.CreateScheduledTask(context);
            NativeHelpers.Run("schtasks.exe", $"/Change /TN \"{name}\" /DISABLE");
            NativeHelpers.Run("schtasks.exe", $"/Change /TN \"{name}\" /ENABLE");
            return Task.FromResult(Ok($"Enabled task {name}", name));
        }
    }

    private sealed class TaskDisable4701 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4701";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var name = NativeHelpers.CreateScheduledTask(context);
            NativeHelpers.Run("schtasks.exe", $"/Change /TN \"{name}\" /DISABLE");
            return Task.FromResult(Ok($"Disabled task {name}", name));
        }
    }

    private sealed class TaskUpdate4702 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4702";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var name = NativeHelpers.CreateScheduledTask(context);
            NativeHelpers.Run("schtasks.exe", $"/Change /TN \"{name}\" /TR \"cmd.exe /c echo LDA\"");
            return Task.FromResult(Ok($"Updated task {name}", name));
        }
    }
}
