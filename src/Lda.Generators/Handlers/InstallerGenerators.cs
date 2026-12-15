using Lda.Core.Models;
using Lda.Generators.Helpers;

namespace Lda.Generators.Handlers;

public static class InstallerGenerators
{
    public static IEnumerable<IEventGenerator> All { get; } = new IEventGenerator[]
    {
        new Msi1033(),
        new Msi11707(),
        new Msi11728(),
        new Msi1034(),
        new Msi1040(),
        new Msi1042()
    };

    private sealed class Msi1033 : SimpleGenerator
    {
        public override string CatalogKey => "MsiInstaller:1033";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            MsiLab.InstallFresh(context, registerRollback: true);
            return Task.FromResult(Ok("Установлен пакет LDA Lab", MsiLab.ProductCode));
        }
    }

    private sealed class Msi11707 : SimpleGenerator
    {
        public override string CatalogKey => "MsiInstaller:11707";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            MsiLab.InstallFresh(context, registerRollback: true);
            return Task.FromResult(Ok("Установка LDA Lab завершена успешно", MsiLab.ProductCode));
        }
    }

    private sealed class Msi11728 : SimpleGenerator
    {
        public override string CatalogKey => "MsiInstaller:11728";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            MsiLab.RepairAndChange();
            context.RegisterRollback(new RollbackAction { Type = "Msi", Target = MsiLab.ProductCode, Marker = context.Marker });
            return Task.FromResult(Ok("Repair и change пакета LDA Lab", MsiLab.ProductCode));
        }
    }

    private sealed class Msi1034 : SimpleGenerator
    {
        public override string CatalogKey => "MsiInstaller:1034";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            MsiLab.Remove();
            return Task.FromResult(Ok("Пакет LDA Lab удалён", MsiLab.ProductCode));
        }
    }

    private sealed class Msi1040 : SimpleGenerator
    {
        public override string CatalogKey => "MsiInstaller:1040";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            MsiLab.InstallFresh(context, registerRollback: true);
            return Task.FromResult(Ok("Начата транзакция Windows Installer", MsiLab.ProductCode));
        }
    }

    private sealed class Msi1042 : SimpleGenerator
    {
        public override string CatalogKey => "MsiInstaller:1042";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            MsiLab.InstallFresh(context, registerRollback: true);
            return Task.FromResult(Ok("Завершена транзакция Windows Installer", MsiLab.ProductCode));
        }
    }
}
