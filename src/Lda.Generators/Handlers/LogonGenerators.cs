using Lda.Core.Models;
using Lda.Generators.Helpers;

namespace Lda.Generators.Handlers;

public static class LogonGenerators
{
    public static IEnumerable<IEventGenerator> All { get; } = new IEventGenerator[]
    {
        new Logon4624(),
        new LogonFail4625(),
        new Logoff4634(),
        new Special4672(),
        new CredVal4776(),
        new Manual4647(),
        new Manual4771(),
        new Manual4778(),
        new Manual4779(),
        new SessionLogon21()
    };

    private sealed class Logon4624 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4624";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var (name, pass) = NativeHelpers.CreateLocalUser(context);
            NativeHelpers.RunAsUser(name, pass);
            return Task.FromResult(Ok($"Logon {name}", name));
        }
    }

    private sealed class LogonFail4625 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4625";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var (name, _) = NativeHelpers.CreateLocalUser(context);
            NativeHelpers.ValidateCredentials(name, "DefinitelyWrong!Pass99", expectFail: true);
            return Task.FromResult(Ok($"Failed logon {name}", name));
        }
    }

    private sealed class Logoff4634 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4634";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var (name, pass) = NativeHelpers.CreateLocalUser(context);
            NativeHelpers.RunAsUser(name, pass);
            Thread.Sleep(800);
            return Task.FromResult(Ok($"Logon/logoff cycle {name}", name));
        }
    }

    private sealed class Special4672 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4672";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var (name, pass) = NativeHelpers.CreateLocalUser(context);
            NativeHelpers.AddToWellKnownGroup(name, "S-1-5-32-544", remove: false);
            try { NativeHelpers.RunAsUser(name, pass); }
            finally { NativeHelpers.AddToWellKnownGroup(name, "S-1-5-32-544", remove: true); }
            return Task.FromResult(Ok($"Privileged logon {name}", name));
        }
    }

    private sealed class CredVal4776 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4776";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var (name, pass) = NativeHelpers.CreateLocalUser(context);
            if (!NativeHelpers.ValidateCredentials(name, pass))
                throw new InvalidOperationException("Сетевой логон не прошёл");
            return Task.FromResult(Ok($"Credential validation {name}", name));
        }
    }

    private sealed class Manual4647 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4647";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default) =>
            Task.FromResult(Manual("4647 обычно требует интерактивного логоффа"));
    }

    private sealed class Manual4771 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4771";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            if (!NativeHelpers.IsDomainController())
                return Task.FromResult(Skip("4771 пишет только контроллер домена. Запись в Security не подделывается.", "DOMAIN_REQUIRED"));

            var domain = NativeHelpers.JoinedDomain() ?? Environment.UserDomainName;
            NativeHelpers.Run("auditpol.exe", "/set /subcategory:{0CCE9242-69AE-11D9-BED3-505054503030} /success:enable /failure:enable");
            var (name, _) = NativeHelpers.CreateLocalUser(context);
            NativeHelpers.FailKerberosPreAuth(domain, name);
            return Task.FromResult(Ok($"Kerberos pre-auth failed for {name}", name));
        }
    }

    private sealed class Manual4778 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4778";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            if (!NativeHelpers.TryReconnectForeignSession(out var detail))
                return Task.FromResult(Skip(detail, "NOT_AVAILABLE"));
            return Task.FromResult(Ok(detail));
        }
    }

    private sealed class Manual4779 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4779";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            if (!NativeHelpers.TryDisconnectForeignSession(out var detail))
                return Task.FromResult(Skip(detail, "NOT_AVAILABLE"));
            return Task.FromResult(Ok(detail));
        }
    }

    private sealed class SessionLogon21 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-TerminalServices-LocalSessionManager:21";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default) =>
            Task.FromResult(Skip("Событие 21 пишется при новом входе в сеанс. Текущий рабочий стол LDA не переключает.", "NOT_AVAILABLE"));
    }
}
