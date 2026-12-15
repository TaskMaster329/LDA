using Lda.Core.Models;
using Lda.Generators.Handlers;

namespace Lda.Generators;

public static class GeneratorRegistry
{
    public static IReadOnlyList<IEventGenerator> CreateAll()
    {
        var list = new List<IEventGenerator>();
        list.AddRange(ProcessGenerators.All);
        list.AddRange(AccountGenerators.All);
        list.AddRange(LogonGenerators.All);
        list.AddRange(TaskGenerators.All);
        list.AddRange(ServiceGenerators.All);
        list.AddRange(FirewallGenerators.All);
        list.AddRange(ApplicationGenerators.All);
        list.AddRange(SysmonGenerators.All);
        list.AddRange(ObjectAccessGenerators.All);
        list.AddRange(PolicyGenerators.All);
        list.AddRange(InstallerGenerators.All);
        list.AddRange(SystemPowerGenerators.All);
        return list;
    }
}
