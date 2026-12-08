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
            // Toggling a subcategory generates 4719; batch audit restore will fix state
            NativeHelpers.Run("auditpol.exe", "/set /subcategory:{0CCE922B-69AE-11D9-BED3-505054503030} /success:enable");
            return Task.FromResult(Ok("Audit policy change 4719"));
        }
    }
}
