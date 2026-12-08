using Lda.Core.Models;
using Lda.Generators.Helpers;

namespace Lda.Generators.Handlers;

public static class AccountGenerators
{
    public static IEnumerable<IEventGenerator> All { get; } = new IEventGenerator[]
    {
        new CreateUser4720(),
        new EnableUser4722(),
        new DisableUser4725(),
        new DeleteUser4726(),
        new ChangeUser4738(),
        new ChangePassword4723(),
        new ResetPassword4724(),
        new GroupMember4732()
    };

    private sealed class CreateUser4720 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4720";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var (name, _) = NativeHelpers.CreateLocalUser(context);
            return Task.FromResult(Ok($"Created user {name}", name));
        }
    }

    private sealed class EnableUser4722 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4722";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var (name, _) = NativeHelpers.CreateLocalUser(context);
            NativeHelpers.Run("net.exe", $"user \"{name}\" /active:no");
            NativeHelpers.Run("net.exe", $"user \"{name}\" /active:yes");
            return Task.FromResult(Ok($"Enabled user {name}", name));
        }
    }

    private sealed class DisableUser4725 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4725";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var (name, _) = NativeHelpers.CreateLocalUser(context);
            NativeHelpers.Run("net.exe", $"user \"{name}\" /active:no");
            return Task.FromResult(Ok($"Disabled user {name}", name));
        }
    }

    private sealed class DeleteUser4726 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4726";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var name = NativeHelpers.MakeName(context.Settings, "del" + Random.Shared.Next(1000, 9999));
            var pass = NativeHelpers.RandomPassword();
            NativeHelpers.Run("net.exe", $"user \"{name}\" \"{pass}\" /add");
            NativeHelpers.Run("net.exe", $"user \"{name}\" /delete");
            return Task.FromResult(Ok($"Deleted user {name}", name));
        }
    }

    private sealed class ChangeUser4738 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4738";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var (name, _) = NativeHelpers.CreateLocalUser(context);
            NativeHelpers.Run("net.exe", $"user \"{name}\" /comment:\"LDA test\"");
            return Task.FromResult(Ok($"Changed user {name}", name));
        }
    }

    private sealed class ChangePassword4723 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4723";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var (name, pass) = NativeHelpers.CreateLocalUser(context);
            var next = NativeHelpers.RandomPassword();
            NativeHelpers.Run("net.exe", $"user \"{name}\" \"{next}\"");
            return Task.FromResult(Ok($"Password changed {name}", name));
        }
    }

    private sealed class ResetPassword4724 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4724";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var (name, _) = NativeHelpers.CreateLocalUser(context);
            var next = NativeHelpers.RandomPassword();
            NativeHelpers.Run("net.exe", $"user \"{name}\" \"{next}\"");
            return Task.FromResult(Ok($"Password reset {name}", name));
        }
    }

    private sealed class GroupMember4732 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4732";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var (name, _) = NativeHelpers.CreateLocalUser(context);
            var group = NativeHelpers.MakeName(context.Settings, "g" + Random.Shared.Next(1000, 9999));
            NativeHelpers.Run("net.exe", $"localgroup \"{group}\" /add");
            context.RegisterRollback(new RollbackAction { Type = "LocalGroup", Target = group, Marker = context.Marker });
            NativeHelpers.Run("net.exe", $"localgroup \"{group}\" \"{name}\" /add");
            return Task.FromResult(Ok($"Added {name} to {group}", name));
        }
    }
}
