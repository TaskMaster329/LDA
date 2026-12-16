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
        new GroupMember4732(),
        new ComputerAccount4741(),
        new UniversalGroup4756(),
        new GlobalGroup4728(),
        new Lockout4740()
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
            NativeHelpers.SetUserDisabled(name, true);
            NativeHelpers.SetUserDisabled(name, false);
            return Task.FromResult(Ok($"Enabled user {name}", name));
        }
    }

    private sealed class DisableUser4725 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4725";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var (name, _) = NativeHelpers.CreateLocalUser(context);
            NativeHelpers.SetUserDisabled(name, true);
            return Task.FromResult(Ok($"Disabled user {name}", name));
        }
    }

    private sealed class DeleteUser4726 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4726";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var (name, _) = NativeHelpers.CreateLocalUser(context);
            NativeHelpers.DeleteLocalUser(name);
            return Task.FromResult(Ok($"Deleted user {name}", name));
        }
    }

    private sealed class ChangeUser4738 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4738";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var (name, _) = NativeHelpers.CreateLocalUser(context);
            NativeHelpers.SetUserComment(name, "LDA test");
            return Task.FromResult(Ok($"Changed user {name}", name));
        }
    }

    private sealed class ChangePassword4723 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4723";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var (name, pass) = NativeHelpers.CreateLocalUser(context);
            NativeHelpers.ChangeOwnPassword(name, pass, pass + "X");
            return Task.FromResult(Ok($"Password changed {name}", name));
        }
    }

    private sealed class ResetPassword4724 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4724";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var (name, _) = NativeHelpers.CreateLocalUser(context);
            NativeHelpers.ResetUserPassword(name, NativeHelpers.PasswordMeetingPolicy(name));
            return Task.FromResult(Ok($"Password reset {name}", name));
        }
    }

    private sealed class GroupMember4732 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4732";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var (name, _) = NativeHelpers.CreateLocalUser(context);
            NativeHelpers.AddToNewLocalGroup(context, name);
            return Task.FromResult(Ok($"Added {name} to a new local group", name));
        }
    }

    private sealed class ComputerAccount4741 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4741";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            if (!NativeHelpers.IsDomainController())
                return Task.FromResult(Skip("4741 пишет только контроллер домена. Запись в Security не подделывается.", "DOMAIN_REQUIRED"));

            var name = "LDA" + Random.Shared.Next(100000, 999999);
            var script = $$"""
                $ErrorActionPreference = 'Stop'
                $root = [ADSI]'LDAP://RootDSE'
                $nc = [string]$root.defaultNamingContext
                $computers = [ADSI]"LDAP://CN=Computers,$nc"
                $created = $false
                try {
                    $c = $computers.Create('computer', 'CN={{name}}')
                    $c.Put('sAMAccountName', '{{name}}$')
                    $c.Put('userAccountControl', 4096)
                    $c.SetInfo()
                    $created = $true
                } finally {
                    if ($created) { $computers.Delete('computer', 'CN={{name}}') }
                }
                """;
            var code = NativeHelpers.RunPowerShell(script);
            if (code != 0)
                throw new InvalidOperationException($"Создание учётной записи компьютера={code}");
            return Task.FromResult(Ok($"Computer account {name} created and removed", name));
        }
    }

    private sealed class UniversalGroup4756 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4756";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            if (!NativeHelpers.IsDomainController())
                return Task.FromResult(Skip("4756 пишет только контроллер домена. Запись в Security не подделывается.", "DOMAIN_REQUIRED"));

            var (member, _) = NativeHelpers.CreateLocalUser(context);
            var name = "LDAU" + Random.Shared.Next(100000, 999999);
            var script = $$"""
                $ErrorActionPreference = 'Stop'
                $root = [ADSI]'LDAP://RootDSE'
                $nc = [string]$root.defaultNamingContext
                $users = [ADSI]"LDAP://CN=Users,$nc"
                $created = $false
                try {
                    $g = $users.Create('group', 'CN={{name}}')
                    $g.Put('sAMAccountName', '{{name}}')
                    $g.Put('groupType', [int]-2147483640)
                    $g.SetInfo()
                    $created = $true
                    $search = New-Object DirectoryServices.DirectorySearcher
                    $search.Filter = '(&(objectCategory=person)(objectClass=user)(sAMAccountName={{member}}))'
                    $found = $search.FindOne()
                    if (-not $found) { throw 'member not found' }
                    $dn = [string]$found.Properties['distinguishedname'][0]
                    $g.PutEx(3, 'member', @($dn))
                    $g.SetInfo()
                } finally {
                    if ($created) { $users.Delete('group', 'CN={{name}}') }
                }
                """;
            var code = NativeHelpers.RunPowerShell(script);
            if (code != 0)
                throw new InvalidOperationException($"Универсальная группа={code}");
            return Task.FromResult(Ok($"Universal group {name} member {member}", name));
        }
    }

    private sealed class GlobalGroup4728 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4728";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            if (!NativeHelpers.IsDomainController())
                return Task.FromResult(Skip("4728 пишет только контроллер домена. Запись в Security не подделывается.", "DOMAIN_REQUIRED"));

            var (member, _) = NativeHelpers.CreateLocalUser(context);
            var name = "LDAG" + Random.Shared.Next(100000, 999999);
            var script = $$"""
                $ErrorActionPreference = 'Stop'
                $root = [ADSI]'LDAP://RootDSE'
                $nc = [string]$root.defaultNamingContext
                $users = [ADSI]"LDAP://CN=Users,$nc"
                $created = $false
                try {
                    $g = $users.Create('group', 'CN={{name}}')
                    $g.Put('sAMAccountName', '{{name}}')
                    $g.Put('groupType', [int]-2147483646)
                    $g.SetInfo()
                    $created = $true
                    $search = New-Object DirectoryServices.DirectorySearcher
                    $search.Filter = '(&(objectCategory=person)(objectClass=user)(sAMAccountName={{member}}))'
                    $found = $search.FindOne()
                    if (-not $found) { throw 'member not found' }
                    $dn = [string]$found.Properties['distinguishedname'][0]
                    $g.PutEx(3, 'member', @($dn))
                    $g.SetInfo()
                } finally {
                    if ($created) { $users.Delete('group', 'CN={{name}}') }
                }
                """;
            var code = NativeHelpers.RunPowerShell(script);
            if (code != 0)
                throw new InvalidOperationException($"Глобальная группа={code}");
            return Task.FromResult(Ok($"Global group {name} member {member}", name));
        }
    }

    private sealed class Lockout4740 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4740";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var threshold = NativeHelpers.LockoutThreshold();
            if (threshold == 0)
                return Task.FromResult(Skip("Порог блокировки равен 0. Доменную политику блокировки LDA не меняет.", "NOT_AVAILABLE"));
            if (threshold > 20)
                return Task.FromResult(Skip($"Порог блокировки {threshold}. Столько неуспешных входов подряд LDA не делает.", "NOT_AVAILABLE"));

            var (name, _) = NativeHelpers.CreateLocalUser(context);
            try
            {
                for (var i = 0; i < threshold; i++)
                    NativeHelpers.ValidateCredentials(name, "Wrong!Lockout1", expectFail: true);
            }
            finally
            {
                try { NativeHelpers.UnlockUser(name); } catch { /* account may already be gone */ }
            }
            return Task.FromResult(Ok($"Lockout after {threshold} failures for {name}", name));
        }
    }
}
