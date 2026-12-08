using Lda.Core;
using Lda.Core.Catalog;
using Lda.Generators;
using Xunit;

namespace Lda.Tests;

public class CatalogTests
{
    public CatalogTests()
    {
        var root = FindRepoRoot();
        LdaPaths.SetRoot(root);
    }

    [Fact]
    public void Catalog_Loads_Events()
    {
        var catalog = new CatalogService();
        var events = catalog.GetEvents(reload: true);
        Assert.True(events.Count >= 50, $"Expected many events, got {events.Count}");
        Assert.Contains(events, e => e.CatalogKey == "Microsoft-Windows-Security-Auditing:4688");
        Assert.Contains(events, e => e.CatalogKey == "Microsoft-Windows-Security-Auditing:4720");
    }

    [Fact]
    public void Generators_Register_Core_Keys()
    {
        var gens = GeneratorRegistry.CreateAll();
        Assert.Contains(gens, g => g.CatalogKey == "Microsoft-Windows-Security-Auditing:4688");
        Assert.Contains(gens, g => g.CatalogKey == "Microsoft-Windows-Security-Auditing:4720");
        Assert.True(gens.Count >= 30, $"Expected many generators, got {gens.Count}");
    }

    private static string FindRepoRoot()
    {
        var dir = new DirectoryInfo(AppContext.BaseDirectory);
        while (dir != null)
        {
            if (File.Exists(Path.Combine(dir.FullName, "catalog", "events.json")))
                return dir.FullName;
            dir = dir.Parent;
        }
        throw new DirectoryNotFoundException("catalog/events.json not found");
    }
}
