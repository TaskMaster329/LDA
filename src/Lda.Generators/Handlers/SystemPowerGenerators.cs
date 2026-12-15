using Lda.Core.Models;
using Lda.Generators.Helpers;

namespace Lda.Generators.Handlers;

public static class SystemPowerGenerators
{
    public static IEnumerable<IEventGenerator> All { get; } = new IEventGenerator[]
    {
        new Shutdown13(),
        new Startup12(),
        new ShutdownInitiated1074(),
        new WindowsShuttingDown4609(),
        new EventLogStopped6006(),
        new EventLogStarted6005(),
        new UnexpectedShutdown6008(),
        new BootConfig4826()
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

    private sealed class ShutdownInitiated1074 : SimpleGenerator
    {
        public override string CatalogKey => "User32:1074";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default) =>
            Task.FromResult(ScheduleReboot(context, "1074 пишется при запуске завершения работы"));
    }

    private sealed class WindowsShuttingDown4609 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4609";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default) =>
            Task.FromResult(ScheduleReboot(context, "4609 пишется когда Windows завершает работу"));
    }

    private sealed class EventLogStopped6006 : SimpleGenerator
    {
        public override string CatalogKey => "EventLog:6006";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default) =>
            Task.FromResult(ScheduleReboot(context, "6006 пишется при остановке журнала"));
    }

    private sealed class EventLogStarted6005 : SimpleGenerator
    {
        public override string CatalogKey => "EventLog:6005";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default) =>
            Task.FromResult(ScheduleReboot(context, "6005 пишется после следующего старта журнала"));
    }

    private sealed class UnexpectedShutdown6008 : SimpleGenerator
    {
        public override string CatalogKey => "EventLog:6008";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            NativeHelpers.WriteUnexpectedShutdown();
            return Task.FromResult(Ok("Событие 6008 записано без отключения питания"));
        }
    }

    private sealed class BootConfig4826 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4826";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default) =>
            Task.FromResult(ScheduleReboot(context, "4826 пишется при следующей загрузке, когда читается BCD"));
    }

    private static GeneratorResult ScheduleReboot(GenerationContext context, string when)
    {
        if (!context.ConfirmIrreversible)
        {
            return new GeneratorResult
            {
                Success = false,
                Status = GenerationStatus.Skipped,
                Message = "Нужно подтверждение: это настоящая перезагрузка или выключение"
            };
        }

        if (!context.InvokePowerAction)
        {
            return new GeneratorResult
            {
                Success = true,
                Status = GenerationStatus.Generated,
                AcceptWithoutRecord = true,
                Message = $"Отложено в конец очереди. {when}."
            };
        }

        var verb = context.PowerActionIsShutdown ? "/s" : "/r";
        var label = context.PowerActionIsShutdown ? "Выключение" : "Перезагрузка";
        var code = NativeHelpers.Run("shutdown.exe", $"{verb} /t 20 /c \"LDA\" /d p:4:1");
        if (code != 0 && code != 1190)
            throw new InvalidOperationException($"shutdown.exe завершился с кодом {code}");

        return new GeneratorResult
        {
            Success = true,
            Status = GenerationStatus.Generated,
            AcceptWithoutRecord = true,
            Message = $"{label} через 20 с. {when}. Отмена: shutdown /a"
        };
    }
}
