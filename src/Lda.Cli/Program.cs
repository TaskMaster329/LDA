using System.CommandLine;
using Lda.Core;
using Lda.Core.Catalog;
using Lda.Core.Orchestration;
using Lda.Generators;
using Lda.Packager;

if (args.Any(a => a.Equals("--credcheck", StringComparison.OrdinalIgnoreCase)))
    return Lda.Generators.Helpers.NativeHelpers.RunCredCheck();

var rootOption = new Option<string?>("--root", "LDA root (catalog/Logs/Reports)");
var keysOption = new Option<string[]>("--keys", "Catalog keys Provider:EventId") { AllowMultipleArgumentsPerToken = true };
var confirmOption = new Option<bool>("--confirm", "Confirm irreversible scenarios");
var domainOption = new Option<bool>("--domain", "Allow AD operations");
var outOption = new Option<string>("--output", () => "", "Output .ps1 path");
var taskNameOption = new Option<string?>("--name", "Task name");
var parallelOption = new Option<bool>("--parallel", "Allow parallel in exported/client run");

var root = new RootCommand("LDA — Windows Event Generation & Validation (native)");
root.AddGlobalOption(rootOption);

var runCmd = new Command("run", "Run selected events");
runCmd.AddOption(keysOption);
runCmd.AddOption(confirmOption);
runCmd.AddOption(domainOption);
runCmd.SetHandler(async (string? rootPath, string[] keys, bool confirm, bool domain) =>
{
    if (!string.IsNullOrWhiteSpace(rootPath)) LdaPaths.SetRoot(rootPath!);
    if (keys is null || keys.Length == 0)
    {
        Console.Error.WriteLine("Specify --keys");
        Environment.ExitCode = 1;
        return;
    }
    var catalog = new CatalogService();
    var events = catalog.ResolveKeys(keys).ToList();
    if (events.Count == 0)
    {
        Console.Error.WriteLine("No events resolved");
        Environment.ExitCode = 1;
        return;
    }
    var orch = new BatchOrchestrator(catalog, GeneratorRegistry.CreateAll());
    var batch = await orch.RunAsync(events, confirm, domain);
    Console.WriteLine($"Done. Generated={batch.Generated} Failed={batch.Failed} Skipped={batch.Skipped} RollbackFailed={batch.RollbackFailed} Report={batch.ReportDirectory}");
    Environment.ExitCode = batch.Failed == 0 ? 0 : 2;
}, rootOption, keysOption, confirmOption, domainOption);

var exportCmd = new Command("export-task", "Export self-extracting client .ps1");
exportCmd.AddOption(keysOption);
exportCmd.AddOption(outOption);
exportCmd.AddOption(taskNameOption);
exportCmd.AddOption(parallelOption);
exportCmd.SetHandler((string? rootPath, string[] keys, string output, string? name, bool parallel) =>
{
    if (!string.IsNullOrWhiteSpace(rootPath)) LdaPaths.SetRoot(rootPath!);
    if (keys is null || keys.Length == 0) throw new InvalidOperationException("Specify --keys");
    if (string.IsNullOrWhiteSpace(output))
        output = Path.Combine(LdaPaths.Root, "Exports", $"LDA-Task-{DateTime.Now:yyyyMMdd-HHmmss}.ps1");

    var catalog = new CatalogService();
    var events = catalog.ResolveKeys(keys).ToList();
    var payload = FindPayloadDir();
    var packager = new TaskPackager();
    var result = packager.Export(events, output, payload, name, parallel);
    Console.WriteLine($"Exported {result.EventCount} events -> {result.OutputPath} ({result.SizeBytes} bytes)");
}, rootOption, keysOption, outOption, taskNameOption, parallelOption);

var listCmd = new Command("list", "List catalog events");
listCmd.SetHandler((string? rootPath) =>
{
    if (!string.IsNullOrWhiteSpace(rootPath)) LdaPaths.SetRoot(rootPath!);
    var catalog = new CatalogService();
    foreach (var e in catalog.GetEvents())
        Console.WriteLine($"{e.CatalogKey}\t{e.SupportStatus}\t{e.NameRu}");
}, rootOption);

root.AddCommand(runCmd);
root.AddCommand(exportCmd);
root.AddCommand(listCmd);

return await root.InvokeAsync(args);

static string FindPayloadDir()
{
    // Prefer published cli next to catalog; fall back to AppContext
    var candidates = new[]
    {
        AppContext.BaseDirectory,
        Path.Combine(LdaPaths.Root, "publish", "cli"),
        Path.Combine(LdaPaths.Root, "src", "Lda.Cli", "bin", "Release", "net8.0-windows")
    };
    foreach (var c in candidates)
    {
        if (File.Exists(Path.Combine(c, "lda.exe")) || File.Exists(Path.Combine(c, "lda.dll")))
            return c;
    }
    return AppContext.BaseDirectory;
}
