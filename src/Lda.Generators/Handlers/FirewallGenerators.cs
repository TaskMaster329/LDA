using Lda.Core.Models;
using Lda.Generators.Helpers;

namespace Lda.Generators.Handlers;

public static class FirewallGenerators
{
    public static IEnumerable<IEventGenerator> All { get; } = new IEventGenerator[]
    {
        new FwAdd4946(),
        new FwMod4947(),
        new FwDel4948(),
        new FwReset4949(),
        new FwSetting4950(),
        new FwProfile4956(),
        new FwNotApplied4957(),
        new FwUnconfigured4958(),
        new FwFilter5447(),
        new FwGpo4954()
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

    private sealed class FwReset4949 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4949";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            if (!context.ConfirmIrreversible)
                return Task.FromResult(Skip("Нужно подтверждение: сброс брандмауэра сразу восстанавливается из снимка"));

            Directory.CreateDirectory(context.StateDir);
            var wfw = Path.Combine(context.StateDir, "firewall.wfw");
            var exp = NativeHelpers.Run("netsh.exe", $"advfirewall export \"{wfw}\"");
            if (exp != 0 || !File.Exists(wfw) || new FileInfo(wfw).Length < 64)
                throw new InvalidOperationException("Не удалось экспортировать правила брандмауэра, сброс отменён");

            context.RegisterRollback(new RollbackAction { Type = "FirewallPolicy", Target = wfw, Marker = context.Marker });
            var reset = NativeHelpers.Run("netsh.exe", "advfirewall reset");
            var imported = NativeHelpers.Run("netsh.exe", $"advfirewall import \"{wfw}\"");
            if (reset != 0)
                throw new InvalidOperationException($"advfirewall reset={reset}. Импорт={imported}. Снимок: {wfw}");
            if (imported != 0)
                throw new InvalidOperationException($"Импорт правил не удался ({imported}). Снимок: {wfw}");
            return Task.FromResult(Ok("Правила брандмауэра сброшены и сразу восстановлены", wfw));
        }
    }

    private sealed class FwSetting4950 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4950";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var show = NativeHelpers.Capture("netsh.exe", "advfirewall show currentprofile");
            var size = 4096;
            foreach (var line in show.Split('\n'))
            {
                if (!line.Contains("MaxFileSize", StringComparison.OrdinalIgnoreCase)) continue;
                var digits = new string(line.Where(char.IsDigit).ToArray());
                if (int.TryParse(digits, out var n) && n > 0) size = n;
            }
            var next = size >= 16384 ? 4096 : size + 1024;
            try
            {
                var code = NativeHelpers.Run("netsh.exe", $"advfirewall set currentprofile logging maxfilesize {next}");
                if (code != 0)
                    throw new InvalidOperationException($"netsh logging maxfilesize={code}");
                Thread.Sleep(400);
            }
            finally
            {
                NativeHelpers.Run("netsh.exe", $"advfirewall set currentprofile logging maxfilesize {size}");
            }
            return Task.FromResult(Ok($"Firewall log size {size} -> {next} -> {size}"));
        }
    }

    private sealed class FwProfile4956 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4956";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            const string script = """
                $ErrorActionPreference = 'Stop'
                $all = @(Get-NetConnectionProfile)
                if ($all.Count -eq 0) { exit 2 }
                $p = $all | Where-Object { [string]$_.NetworkCategory -ne 'DomainAuthenticated' } | Select-Object -First 1
                if (-not $p) { exit 3 }
                $old = [string]$p.NetworkCategory
                $next = if ($old -eq 'Private') { 'Public' } else { 'Private' }
                $changed = $false
                try {
                    Set-NetConnectionProfile -InterfaceIndex $p.InterfaceIndex -NetworkCategory $next
                    $changed = $true
                    Start-Sleep -Milliseconds 700
                } finally {
                    if ($changed) {
                        Set-NetConnectionProfile -InterfaceIndex $p.InterfaceIndex -NetworkCategory $old
                    }
                }
                """;
            var code = NativeHelpers.RunPowerShell(script);
            if (code == 2) return Task.FromResult(Skip("Нет активного сетевого профиля", "NOT_AVAILABLE"));
            if (code == 3) return Task.FromResult(Skip("Доменный профиль сети не меняется", "NOT_AVAILABLE"));
            if (code != 0) throw new InvalidOperationException($"Смена категории сети={code}");
            return Task.FromResult(Ok("Категория сети изменена и возвращена"));
        }
    }

    private sealed class FwNotApplied4957 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4957";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var name = NativeHelpers.MakeName(context.Settings, "FW4957" + Random.Shared.Next(1000, 9999));
            var missing = Path.Combine(context.StateDir, "missing-4957.exe");
            Directory.CreateDirectory(context.StateDir);
            context.RegisterRollback(new RollbackAction { Type = "FirewallRule", Target = name, Marker = context.Marker });
            var code = NativeHelpers.Run("netsh.exe",
                $"advfirewall firewall add rule name=\"{name}\" dir=in action=block program=\"{missing}\" enable=yes");
            Thread.Sleep(500);
            NativeHelpers.Run("netsh.exe", $"advfirewall firewall delete rule name=\"{name}\"");
            if (code != 0)
                throw new InvalidOperationException($"netsh add missing program={code}");
            return Task.FromResult(Ok($"Rule for missing program {name}", name));
        }
    }

    private sealed class FwUnconfigured4958 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4958";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var name = NativeHelpers.MakeName(context.Settings, "FW4958" + Random.Shared.Next(1000, 9999));
            context.RegisterRollback(new RollbackAction { Type = "FirewallRule", Target = name, Marker = context.Marker });
            try
            {
                AddUnconfiguredRule(name);
            }
            catch (Exception ex)
            {
                var code = NativeHelpers.Run("netsh.exe",
                    $"advfirewall firewall add rule name=\"{name}\" dir=in action=allow interface=\"LDA-NoSuchNic\" protocol=TCP localport=65522");
                if (code != 0)
                    throw new InvalidOperationException($"Правило для отсутствующего интерфейса не создано ({code}): {ex.Message}");
            }
            Thread.Sleep(500);
            NativeHelpers.Run("netsh.exe", $"advfirewall firewall delete rule name=\"{name}\"");
            return Task.FromResult(Ok($"Rule for missing interface {name}", name));
        }

        private static void AddUnconfiguredRule(string name)
        {
            var ruleType = Type.GetTypeFromProgID("HNetCfg.FWRule")
                ?? throw new InvalidOperationException("HNetCfg.FWRule недоступен");
            var policyType = Type.GetTypeFromProgID("HNetCfg.FwPolicy2")
                ?? throw new InvalidOperationException("HNetCfg.FwPolicy2 недоступен");
            dynamic rule = Activator.CreateInstance(ruleType)!;
            rule.Name = name;
            rule.Description = "LDA";
            rule.Protocol = 6;
            rule.LocalPorts = "65522";
            rule.Direction = 1;
            rule.Action = 1;
            rule.Enabled = true;
            rule.InterfaceNames = new[] { "LDA-NoSuchNic" };
            dynamic policy = Activator.CreateInstance(policyType)!;
            policy.Rules.Add(rule);
        }
    }

    private sealed class FwFilter5447 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:5447";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            NativeHelpers.Run("auditpol.exe", "/set /subcategory:{0CCE9233-69AE-11D9-BED3-505054503030} /success:enable /failure:enable");
            var name = NativeHelpers.CreateFirewallRule(context);
            var code = NativeHelpers.Run("netsh.exe", $"advfirewall firewall set rule name=\"{name}\" new localport=65527");
            if (code != 0)
                throw new InvalidOperationException($"netsh set rule={code}");
            return Task.FromResult(Ok($"WFP filter changed {name}", name));
        }
    }

    private sealed class FwGpo4954 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4954";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            if (NativeHelpers.JoinedDomain() == null)
                return Task.FromResult(Skip("4954 появляется при применении доменной политики брандмауэра", "DOMAIN_REQUIRED"));
            var code = NativeHelpers.Run("gpupdate.exe", "/force /target:computer", 180_000);
            if (code != 0)
                throw new InvalidOperationException($"gpupdate={code}");
            return Task.FromResult(Ok("gpupdate /force для политики брандмауэра"));
        }
    }
}
