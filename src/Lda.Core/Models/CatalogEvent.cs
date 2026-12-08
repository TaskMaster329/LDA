using System.Text.Json.Serialization;

namespace Lda.Core.Models;

public sealed class CatalogEvent
{
    [JsonPropertyName("catalogKey")] public string CatalogKey { get; set; } = "";
    [JsonPropertyName("eventId")] public int EventId { get; set; }
    [JsonPropertyName("name")] public string Name { get; set; } = "";
    [JsonPropertyName("nameRu")] public string NameRu { get; set; } = "";
    [JsonPropertyName("provider")] public string Provider { get; set; } = "";
    [JsonPropertyName("channel")] public string Channel { get; set; } = "";
    [JsonPropertyName("category")] public string Category { get; set; } = "";
    [JsonPropertyName("description")] public string Description { get; set; } = "";
    [JsonPropertyName("requirements")] public List<string> Requirements { get; set; } = new();
    [JsonPropertyName("auditPolicy")] public List<string> AuditPolicy { get; set; } = new();
    [JsonPropertyName("privileges")] public List<string> Privileges { get; set; } = new();
    [JsonPropertyName("generationMethod")] public string GenerationMethod { get; set; } = "Native";
    [JsonPropertyName("supportStatus")] public string SupportStatus { get; set; } = "CONDITIONAL";
    [JsonPropertyName("rollback")] public string Rollback { get; set; } = "NOT_REQUIRED";
    [JsonPropertyName("componentDependency")] public string? ComponentDependency { get; set; }
    [JsonPropertyName("limitations")] public string Limitations { get; set; } = "";
    [JsonPropertyName("plannedActions")] public string PlannedActions { get; set; } = "";
    [JsonPropertyName("requiresConfirmation")] public bool RequiresConfirmation { get; set; }
    [JsonPropertyName("generator")] public string? Generator { get; set; }

    public string SupportStatusRu => SupportStatus switch
    {
        "SUPPORTED" => "Можно запускать",
        "CONDITIONAL" => "Нужны условия",
        "MANUAL" => "Только вручную",
        "UNSUPPORTED" => "Запрещено",
        _ => SupportStatus
    };

    public string ChannelShort =>
        Channel == "Microsoft-Windows-Sysmon/Operational" ? "Sysmon" :
        Channel.Contains("TerminalServices", StringComparison.OrdinalIgnoreCase) ? "RDP" :
        Channel;
}

public sealed class CatalogDocument
{
    [JsonPropertyName("schemaVersion")] public string SchemaVersion { get; set; } = "1.0";
    [JsonPropertyName("events")] public List<CatalogEvent> Events { get; set; } = new();
}

public sealed class LdaSettings
{
    public string Version { get; set; } = "1.4.0";
    public string DisplayName { get; set; } = "LDA";
    public VerifierSettings Verifier { get; set; } = new();
    public RollbackSettings Rollback { get; set; } = new();
    public ExecutionSettings Execution { get; set; } = new();
    public TestObjectSettings TestObjects { get; set; } = new();
    public DomainSettings Domain { get; set; } = new();
}

public sealed class VerifierSettings
{
    public int TimeoutSeconds { get; set; } = 12;
    public int PollIntervalMs { get; set; } = 400;
    public int MaxEventsToScan { get; set; } = 200;
}

public sealed class RollbackSettings
{
    public bool Enabled { get; set; } = true;
    public bool VerifyAfterRollback { get; set; } = true;
    public bool KeepStateOnFailure { get; set; } = true;
}

public sealed class ExecutionSettings
{
    public bool StopOnError { get; set; }
    public int DelayBetweenEventsMs { get; set; } = 400;
    public bool ConfirmIrreversible { get; set; } = true;
    public int MaxParallel { get; set; } = 3;
    public bool ParallelEnabled { get; set; } = true;
}

public sealed class TestObjectSettings
{
    public string NamePrefix { get; set; } = "LDA_";
    public int PasswordLength { get; set; } = 24;
    public string ServiceBinPath { get; set; } = @"C:\Windows\System32\cmd.exe /c exit 0";
}

public sealed class DomainSettings
{
    public bool Enabled { get; set; }
    public bool RequireExplicitConsent { get; set; } = true;
    public string TestOuDn { get; set; } = "";
}
