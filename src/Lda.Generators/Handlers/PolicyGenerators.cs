using Lda.Core.Models;
using Lda.Generators.Helpers;

namespace Lda.Generators.Handlers;

public static class PolicyGenerators
{
    public static IEnumerable<IEventGenerator> All { get; } = new IEventGenerator[]
    {
        new AuditPolicyChange4719(),
        new CentralAccess4819(),
        new GpoApplied6144(),
        new GpoError6145()
    };

    private sealed class AuditPolicyChange4719 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4719";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            const string termination = "{0CCE922C-69AE-11D9-BED3-505054503030}";
            NativeHelpers.Run("auditpol.exe", "/set /subcategory:{0CCE922F-69AE-11D9-BED3-505054503030} /success:enable");
            NativeHelpers.Run("auditpol.exe", $"/set /subcategory:{termination} /success:disable");
            Thread.Sleep(300);
            NativeHelpers.Run("auditpol.exe", $"/set /subcategory:{termination} /success:enable");
            Thread.Sleep(400);
            return Task.FromResult(Ok("Audit policy toggled (Process Termination)"));
        }
    }

    private sealed class CentralAccess4819 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4819";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            if (NativeHelpers.JoinedDomain() == null)
                return Task.FromResult(Skip("4819 требует Central Access Policy домена и не подделывается", "DOMAIN_REQUIRED"));

            using var cap = Microsoft.Win32.Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Control\Lsa\CentralizedAccessPolicies");
            if (cap == null || (cap.ValueCount == 0 && cap.SubKeyCount == 0))
                return Task.FromResult(Skip("На компьютере нет Central Access Policy", "NOT_AVAILABLE"));

            var code = NativeHelpers.Run("gpupdate.exe", "/force /target:computer", 180_000);
            if (code != 0)
                throw new InvalidOperationException($"gpupdate={code}");
            return Task.FromResult(Ok("Обновление групповой политики для Central Access Policy"));
        }
    }

    private sealed class GpoApplied6144 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:6144";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var code = NativeHelpers.Run("gpupdate.exe", "/force /target:computer", 180_000);
            if (code != 0)
                throw new InvalidOperationException($"gpupdate={code}");
            return Task.FromResult(Ok("gpupdate /force /target:computer"));
        }
    }

    private sealed class GpoError6145 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:6145";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            Directory.CreateDirectory(context.StateDir);
            var gpt = Path.Combine(Environment.SystemDirectory, @"GroupPolicy\Machine\Microsoft\Windows NT\SecEdit\GptTmpl.inf");
            var gptBackup = Path.Combine(context.StateDir, "GptTmpl.inf.bak");
            var exportPath = Path.Combine(context.StateDir, "sec-export.inf");
            var existed = File.Exists(gpt);
            if (existed)
            {
                Directory.CreateDirectory(Path.GetDirectoryName(gpt)!);
                File.Copy(gpt, gptBackup, true);
            }
            else
            {
                Directory.CreateDirectory(Path.GetDirectoryName(gpt)!);
            }

            var exported = NativeHelpers.Run("secedit.exe", $"/export /cfg \"{exportPath}\" /quiet");
            if (exported != 0 || !File.Exists(exportPath))
                throw new InvalidOperationException($"secedit /export={exported}");
            var beforeRight = FindRight(exportPath, "SeDenyNetworkLogonRight");

            try
            {
                var text = existed ? File.ReadAllText(gpt) : """
                    [Unicode]
                    Unicode=yes
                    [Version]
                    signature="$CHICAGO$"
                    Revision=1
                    [Privilege Rights]
                    """;
                if (!text.Contains("[Privilege Rights]", StringComparison.OrdinalIgnoreCase))
                    text += "\r\n[Privilege Rights]\r\n";
                text += "SeDenyNetworkLogonRight = LDA_NoSuchAccount_6145\r\n";
                File.WriteAllText(gpt, text, System.Text.Encoding.Unicode);
                NativeHelpers.Run("auditpol.exe", "/set /subcategory:{0CCE9234-69AE-11D9-BED3-505054503030} /success:enable /failure:enable");
                NativeHelpers.Run("gpupdate.exe", "/force /target:computer", 180_000);
            }
            finally
            {
                if (existed) File.Copy(gptBackup, gpt, true);
                else if (File.Exists(gpt)) File.Delete(gpt);

                var db = Path.Combine(context.StateDir, "lda-restore.sdb");
                NativeHelpers.Run("secedit.exe", $"/configure /db \"{db}\" /cfg \"{exportPath}\" /overwrite /areas USER_RIGHTS /quiet");
            }

            var afterExport = Path.Combine(context.StateDir, "sec-after.inf");
            NativeHelpers.Run("secedit.exe", $"/export /cfg \"{afterExport}\" /quiet");
            if (File.Exists(afterExport) && FindRight(afterExport, "SeDenyNetworkLogonRight") != beforeRight)
            {
                var db = Path.Combine(context.StateDir, "lda-restore2.sdb");
                NativeHelpers.Run("secedit.exe", $"/configure /db \"{db}\" /cfg \"{exportPath}\" /overwrite /areas USER_RIGHTS /quiet");
                throw new InvalidOperationException("Право SeDenyNetworkLogonRight изменилось и было повторно восстановлено из снимка");
            }

            return Task.FromResult(Ok("Локальная политика с неразрешимым именем обработана и восстановлена"));
        }

        private static string? FindRight(string inf, string right)
        {
            foreach (var line in File.ReadAllLines(inf))
            {
                var trimmed = line.Trim();
                if (trimmed.StartsWith(right, StringComparison.OrdinalIgnoreCase))
                    return trimmed;
            }
            return null;
        }
    }
}
