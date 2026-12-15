using Lda.Core.Models;
using Lda.Generators.Helpers;

namespace Lda.Generators.Handlers;

public static class PolicyGenerators
{
    public static IEnumerable<IEventGenerator> All { get; } = new IEventGenerator[]
    {
        new AuditPolicyChange4719()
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
}
