using Lda.Core;
using Lda.Core.Catalog;
using Lda.Generators;
using Lda.Generators.Helpers;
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
        var shutdown = events.Single(e => e.CatalogKey == "EventLog:6008");
        Assert.Equal("SUPPORTED", shutdown.SupportStatus);
        Assert.False(shutdown.RequiresConfirmation);
        var pipe = events.Single(e => e.CatalogKey == "Service Control Manager:7009");
        Assert.Equal("SUPPORTED", pipe.SupportStatus);
    }

    [Fact]
    public void Generators_Register_Core_Keys()
    {
        var gens = GeneratorRegistry.CreateAll();
        Assert.Contains(gens, g => g.CatalogKey == "Microsoft-Windows-Security-Auditing:4688");
        Assert.Contains(gens, g => g.CatalogKey == "Microsoft-Windows-Security-Auditing:4720");
        Assert.Contains(gens, g => g.CatalogKey == "MsiInstaller:1033");
        Assert.Contains(gens, g => g.CatalogKey == "MsiInstaller:11728");
        Assert.Contains(gens, g => g.CatalogKey == "Microsoft-Windows-Kernel-General:13");
        Assert.Contains(gens, g => g.CatalogKey == "Service Control Manager:7009");
        Assert.Contains(gens, g => g.CatalogKey == "Service Control Manager:7011");
        Assert.Contains(gens, g => g.CatalogKey == "Service Control Manager:7034");
        Assert.Contains(gens, g => g.CatalogKey == "EventLog:6008");
        Assert.Contains(gens, g => g.CatalogKey == "Microsoft-Windows-Security-Auditing:6145");
        Assert.Contains(gens, g => g.CatalogKey == "Microsoft-Windows-Sysmon:18");
        Assert.Contains(gens, g => g.CatalogKey == "MsiInstaller:1042");
        Assert.Contains(gens, g => g.CatalogKey == "Service Control Manager:7001");
        Assert.Contains(gens, g => g.CatalogKey == "Microsoft-Windows-Security-Auditing:5447");
        Assert.Contains(gens, g => g.CatalogKey == "Microsoft-Windows-Security-Auditing:4674");
        Assert.True(gens.Count >= 30, $"Expected many generators, got {gens.Count}");
    }

    [Fact]
    public void MsiLab_Builds_Package()
    {
        var path = Path.Combine(Path.GetTempPath(), "LDALab-unit.msi");
        if (File.Exists(path)) File.Delete(path);
        MsiLab.Build(path);
        Assert.True(new FileInfo(path).Length > 4096);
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
