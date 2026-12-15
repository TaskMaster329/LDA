namespace Lda.Core.Models;

public enum GenerationStatus
{
    Pending,
    Preparing,
    Generating,
    Verifying,
    Generated,
    Timeout,
    Failed,
    Skipped,
    ManualRequired,
    Rollback
}

public sealed class ExecutionResult
{
    public string ExecutionId { get; set; } = "";
    public string CatalogKey { get; set; } = "";
    public int EventId { get; set; }
    public string Provider { get; set; } = "";
    public string Channel { get; set; } = "";
    public GenerationStatus GenerationStatus { get; set; } = GenerationStatus.Pending;
    public string RollbackStatus { get; set; } = "PENDING";
    public long? EventRecordId { get; set; }
    public string? Message { get; set; }
    public string? Error { get; set; }
    public DateTimeOffset StartTime { get; set; }
    public DateTimeOffset? EndTime { get; set; }
}

public sealed class BatchResult
{
    public string BatchId { get; set; } = "";
    public List<ExecutionResult> Results { get; set; } = new();
    public string? ReportDirectory { get; set; }
    public int MaxParallel { get; set; }
    public int Generated => Results.Count(r => r.GenerationStatus == GenerationStatus.Generated);
    public int Failed => Results.Count(r => r.GenerationStatus is GenerationStatus.Failed or GenerationStatus.Timeout);
    public int Skipped => Results.Count(r => r.GenerationStatus is GenerationStatus.Skipped or GenerationStatus.ManualRequired);
    public int RollbackFailed => Results.Count(r => r.RollbackStatus == "ROLLBACK_FAILED");
}

public sealed class GeneratorResult
{
    public bool Success { get; set; }
    public GenerationStatus Status { get; set; } = GenerationStatus.Generated;
    public string Message { get; set; } = "";
    public string? Error { get; set; }
    public string? Marker { get; set; }
    /// <summary>Generator already did the real action; the event is written later (controlled reboot).</summary>
    public bool AcceptWithoutRecord { get; set; }
}

public sealed class GenerationContext
{
    public required string ExecutionId { get; init; }
    public required CatalogEvent Event { get; init; }
    public required LdaSettings Settings { get; init; }
    public required string StateDir { get; init; }
    public required string Marker { get; init; }
    public bool DomainConsent { get; init; }
    public bool ConfirmIrreversible { get; init; }
    /// <summary>Only the last deferred reboot/shutdown event in a batch actually calls shutdown.exe.</summary>
    public bool InvokePowerAction { get; init; }
    public bool PowerActionIsShutdown { get; init; }
    public required Action<RollbackAction> RegisterRollback { get; init; }
}

public sealed class RollbackAction
{
    public string Type { get; set; } = "";
    public string Target { get; set; } = "";
    public string Marker { get; set; } = "";
    public Dictionary<string, string?> Data { get; set; } = new();
}

public interface IEventGenerator
{
    string CatalogKey { get; }
    Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default);
}
