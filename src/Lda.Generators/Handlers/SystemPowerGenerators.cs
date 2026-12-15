using Lda.Core.Models;
using Lda.Generators.Helpers;

namespace Lda.Generators.Handlers;

public static class SystemPowerGenerators
{
    public static IEnumerable<IEventGenerator> All { get; } = new IEventGenerator[]
    {
        new Shutdown13(),
        new Startup12()
    };

    private sealed class Shutdown13 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Kernel-General:13";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default) =>
            Task.FromResult(ScheduleReboot(context, "13 пишется в момент начала завершения работы"));
    }

    private sealed class Startup12 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Kernel-General:12";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default) =>
            Task.FromResult(ScheduleReboot(context, "12 пишется после следующего старта ОС"));
    }

    private static GeneratorResult ScheduleReboot(GenerationContext context, string when)
    {
        if (!context.ConfirmIrreversible)
        {
            return new GeneratorResult
            {
                Success = false,
                Status = GenerationStatus.Skipped,
                Message = "Нужно подтверждение: это настоящая перезагрузка"
            };
        }

        var code = NativeHelpers.Run("shutdown.exe", "/r /t 20 /c \"LDA: Kernel-General\" /d p:4:1");
        if (code != 0 && code != 1190)
            throw new InvalidOperationException($"shutdown.exe завершился с кодом {code}");

        return new GeneratorResult
        {
            Success = true,
            Status = GenerationStatus.Generated,
            AcceptWithoutRecord = true,
            Message = $"Перезагрузка через 20 с. Событие {when}. Отмена: shutdown /a"
        };
    }
}
