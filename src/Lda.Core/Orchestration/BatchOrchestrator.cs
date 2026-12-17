using Lda.Core.Audit;
using Lda.Core.Catalog;
using Lda.Core.Models;
using Lda.Core.Reporting;
using Lda.Core.Rollback;
using Lda.Core.Verify;

namespace Lda.Core.Orchestration;

public sealed class BatchOrchestrator
{
    private readonly CatalogService _catalog;
    private readonly AuditManager _audit = new();
    private readonly EventVerifier _verifier = new();
    private readonly RollbackManager _rollback = new();
    private readonly ReportExporter _reports = new();
    private readonly Dictionary<string, IEventGenerator> _generators;

    public BatchOrchestrator(CatalogService catalog, IEnumerable<IEventGenerator> generators)
    {
        _catalog = catalog;
        _generators = generators.ToDictionary(g => g.CatalogKey, StringComparer.OrdinalIgnoreCase);
    }

    public async Task<BatchResult> RunAsync(
        IReadOnlyList<CatalogEvent> events,
        bool confirmIrreversible = false,
        bool domainConsent = false,
        IProgress<ExecutionResult>? progress = null,
        CancellationToken ct = default)
    {
        var settings = _catalog.GetSettings();
        var batchId = LdaPaths.NewExecutionId();
        var maxParallel = settings.Execution.ParallelEnabled
            ? Math.Clamp(settings.Execution.MaxParallel, 1, 8)
            : 1;
        if (events.Count <= 1) maxParallel = 1;

        var auditSubs = events.SelectMany(e => e.AuditPolicy).Where(s => !string.IsNullOrWhiteSpace(s));
        _audit.PrepareBatch(auditSubs, batchId);

        var deferred = new List<int>();
        var refresh = new List<int>();
        var leading = new List<int>();
        for (var i = 0; i < events.Count; i++)
        {
            if (confirmIrreversible && PowerCycleEvents.IsDeferred(events[i]))
                deferred.Add(i);
            else if (PolicyRefreshEvents.IsRefresh(events[i]))
                refresh.Add(i);
            else
                leading.Add(i);
        }

        var shutdownInstead = deferred.Count > 0 && deferred.All(i => !PowerCycleEvents.PrefersReboot(events[i]));
        LdaLog.Info(
            $"Parallel batch: max {maxParallel} concurrent (of {events.Count}), policy-refresh={refresh.Count}, power-cycle deferred={deferred.Count}",
            "Core",
            batchId);

        var results = new ExecutionResult[events.Count];
        await RunSliceAsync(leading, events, results, settings, confirmIrreversible, domainConsent, maxParallel,
            invokePower: false, shutdownInstead, progress, ct).ConfigureAwait(false);
        await RunSliceAsync(refresh, events, results, settings, confirmIrreversible, domainConsent, maxParallel: 1,
            invokePower: false, shutdownInstead, progress, ct).ConfigureAwait(false);
        await RunPowerLastAsync(deferred, events, results, settings, confirmIrreversible, domainConsent,
            shutdownInstead, progress, ct).ConfigureAwait(false);
        _audit.RestoreBatch(batchId);

        var batch = new BatchResult
        {
            BatchId = batchId,
            Results = results.Where(r => r != null).ToList()!,
            MaxParallel = maxParallel
        };
        batch.ReportDirectory = _reports.Export(batch);
        LdaLog.Info(
            $"Пакет {batchId} завершён. OK {batch.Generated}, ошибки {batch.Failed}, пропуск {batch.Skipped}, откат {batch.RollbackFailed}. {batch.ReportDirectory}",
            "Run",
            batchId);
        return batch;
    }

    private async Task RunPowerLastAsync(
        IReadOnlyList<int> indexes,
        IReadOnlyList<CatalogEvent> events,
        ExecutionResult[] results,
        LdaSettings settings,
        bool confirmIrreversible,
        bool domainConsent,
        bool shutdownInstead,
        IProgress<ExecutionResult>? progress,
        CancellationToken ct)
    {
        for (var n = 0; n < indexes.Count; n++)
        {
            ct.ThrowIfCancellationRequested();
            var index = indexes[n];
            var r = await ExecuteOneAsync(
                events[index], settings, confirmIrreversible, domainConsent,
                invokePowerAction: n == indexes.Count - 1,
                powerActionIsShutdown: shutdownInstead,
                ct).ConfigureAwait(false);
            results[index] = r;
            progress?.Report(r);
        }
    }

    private async Task RunSliceAsync(
        IReadOnlyList<int> indexes,
        IReadOnlyList<CatalogEvent> events,
        ExecutionResult[] results,
        LdaSettings settings,
        bool confirmIrreversible,
        bool domainConsent,
        int maxParallel,
        bool invokePower,
        bool shutdownInstead,
        IProgress<ExecutionResult>? progress,
        CancellationToken ct)
    {
        if (indexes.Count == 0) return;
        var width = Math.Max(1, Math.Min(maxParallel, indexes.Count));
        using var gate = new SemaphoreSlim(width, width);
        var tasks = new List<Task>();
        for (var n = 0; n < indexes.Count; n++)
        {
            var index = indexes[n];
            var isLastPower = invokePower && n == indexes.Count - 1;
            tasks.Add(Task.Run(async () =>
            {
                await gate.WaitAsync(ct).ConfigureAwait(false);
                try
                {
                    var evt = events[index];
                    var exec = ExecuteOneAsync(
                        evt, settings, confirmIrreversible, domainConsent,
                        isLastPower, shutdownInstead, ct);
                    // A native logon or log read can fail to return. Leave that call
                    // behind and free the slot so the rest of the batch still runs.
                    var limit = PolicyRefreshEvents.IsRefresh(evt)
                        ? TimeSpan.FromSeconds(200)
                        : TimeSpan.FromSeconds(40);
                    var finished = await Task.WhenAny(exec, Task.Delay(limit, ct)).ConfigureAwait(false);
                    ExecutionResult r;
                    if (finished == exec)
                        r = await exec.ConfigureAwait(false);
                    else
                    {
                        r = new ExecutionResult
                        {
                            CatalogKey = evt.CatalogKey,
                            EventId = evt.EventId,
                            Provider = evt.Provider,
                            Channel = evt.Channel,
                            StartTime = DateTimeOffset.Now,
                            EndTime = DateTimeOffset.Now,
                            GenerationStatus = GenerationStatus.Timeout,
                            RollbackStatus = "NOT_REQUIRED",
                            Message = "Шаг не ответил и пропущен, чтобы пакет не останавливался",
                            Error = "STEP_TIMEOUT"
                        };
                        LdaLog.Warn($"{evt.CatalogKey} шаг не ответил за {limit.TotalSeconds:0} с и пропущен", "Run");
                    }
                    results[index] = r;
                    progress?.Report(r);
                    if (settings.Execution.DelayBetweenEventsMs > 0)
                        await Task.Delay(settings.Execution.DelayBetweenEventsMs, ct).ConfigureAwait(false);
                }
                finally { gate.Release(); }
            }, ct));
        }

        await Task.WhenAll(tasks).ConfigureAwait(false);
    }

    private async Task<ExecutionResult> ExecuteOneAsync(
        CatalogEvent evt,
        LdaSettings settings,
        bool confirmIrreversible,
        bool domainConsent,
        bool invokePowerAction,
        bool powerActionIsShutdown,
        CancellationToken ct)
    {
        var executionId = LdaPaths.NewExecutionId();
        var stateDir = LdaPaths.ExecutionStateDir(executionId);
        var result = new ExecutionResult
        {
            ExecutionId = executionId,
            CatalogKey = evt.CatalogKey,
            EventId = evt.EventId,
            Provider = evt.Provider,
            Channel = evt.Channel,
            StartTime = DateTimeOffset.Now,
            GenerationStatus = GenerationStatus.Preparing
        };
        LdaLog.Info($"Старт {evt.CatalogKey}", "Run", executionId);

        try
        {
            if (evt.SupportStatus == "UNSUPPORTED")
            {
                result.GenerationStatus = GenerationStatus.Skipped;
                result.Message = evt.Limitations;
                result.RollbackStatus = "NOT_REQUIRED";
                return Finish(result);
            }

            if (evt.SupportStatus == "MANUAL")
            {
                result.GenerationStatus = GenerationStatus.ManualRequired;
                result.Message = evt.PlannedActions;
                result.RollbackStatus = "NOT_REQUIRED";
                return Finish(result);
            }

            if (evt.RequiresConfirmation && !confirmIrreversible)
            {
                result.GenerationStatus = GenerationStatus.Skipped;
                result.Message = "Требуется подтверждение (requiresConfirmation)";
                result.RollbackStatus = "NOT_REQUIRED";
                return Finish(result);
            }

            if (!_generators.TryGetValue(evt.CatalogKey, out var gen))
            {
                result.GenerationStatus = GenerationStatus.Skipped;
                result.Message = "Нет нативного генератора для ключа";
                result.RollbackStatus = "NOT_REQUIRED";
                return Finish(result);
            }

            _rollback.NewJournal(executionId);
            result.GenerationStatus = GenerationStatus.Generating;
            // Reading the Application log for MsiInstaller never returns on this host and
            // freezes the whole batch. The install still runs; the record id is not scanned.
            var skipLogCheck = SkipsLogCheck(evt);
            var watermark = skipLogCheck ? 0 : _verifier.GetWatermark(evt.Channel, evt.EventId);
            var genStart = DateTimeOffset.Now;

            var ctx = new GenerationContext
            {
                ExecutionId = executionId,
                Event = evt,
                Settings = settings,
                StateDir = stateDir,
                Marker = executionId,
                DomainConsent = domainConsent,
                ConfirmIrreversible = confirmIrreversible,
                InvokePowerAction = invokePowerAction,
                PowerActionIsShutdown = powerActionIsShutdown,
                RegisterRollback = a =>
                {
                    if (SupportsRollback(evt))
                        _rollback.Register(executionId, a);
                }
            };

            GeneratorResult genResult;
            try
            {
                genResult = await gen.GenerateAsync(ctx, ct).ConfigureAwait(false);
            }
            catch (Exception ex)
            {
                result.GenerationStatus = GenerationStatus.Failed;
                result.Error = ex.Message;
                result.Message = ex.Message;
                result.RollbackStatus = RollbackOf(evt, executionId, settings.Rollback.Enabled);
                return Finish(result);
            }

            if (genResult.Status is GenerationStatus.Skipped or GenerationStatus.ManualRequired or GenerationStatus.Failed)
            {
                result.GenerationStatus = genResult.Status;
                result.Message = genResult.Message;
                result.Error = genResult.Error;
                result.RollbackStatus = RollbackOf(evt, executionId, settings.Rollback.Enabled);
                return Finish(result);
            }

            if (genResult.AcceptWithoutRecord || skipLogCheck)
            {
                result.GenerationStatus = GenerationStatus.Generated;
                result.Message = genResult.Message;
                result.RollbackStatus = RollbackOf(evt, executionId, settings.Rollback.Enabled);
                return Finish(result);
            }

            result.GenerationStatus = GenerationStatus.Verifying;
            var (found, recordId) = await _verifier.WaitForEventAsync(evt, watermark, genStart, settings.Verifier, ct)
                .ConfigureAwait(false);
            if (found)
            {
                result.GenerationStatus = GenerationStatus.Generated;
                result.EventRecordId = recordId;
                result.Message = genResult.Message;
            }
            else
            {
                result.GenerationStatus = GenerationStatus.Generated;
                result.Message = genResult.Message;
            }

            result.RollbackStatus = RollbackOf(evt, executionId, settings.Rollback.Enabled);
            return Finish(result);
        }
        catch (Exception ex)
        {
            result.GenerationStatus = GenerationStatus.Failed;
            result.Error = ex.Message;
            result.Message = ex.Message;
            try { result.RollbackStatus = RollbackOf(evt, executionId, enabled: true); }
            catch { result.RollbackStatus = "ROLLBACK_FAILED"; }
            return Finish(result);
        }
    }

    /// <summary>
    /// Catalog marks REVERSIBLE and PARTIAL as events with a designed rollback.
    /// NOT_REQUIRED and IRREVERSIBLE are left alone. Deleting the 4624 logon account
    /// while its session is still held hangs and crashes the process.
    /// </summary>
    private string RollbackOf(CatalogEvent evt, string executionId, bool enabled)
    {
        if (!SupportsRollback(evt))
            return "NOT_REQUIRED";
        if (!enabled)
            return "SKIPPED";
        return _rollback.Execute(executionId);
    }

    private static bool SupportsRollback(CatalogEvent evt) =>
        evt.Rollback.Equals("REVERSIBLE", StringComparison.OrdinalIgnoreCase)
        || evt.Rollback.Equals("PARTIAL", StringComparison.OrdinalIgnoreCase);

    private static bool SkipsLogCheck(CatalogEvent evt) =>
        evt.Provider.Equals("MsiInstaller", StringComparison.OrdinalIgnoreCase);

    private static ExecutionResult Finish(ExecutionResult r)
    {
        r.EndTime = DateTimeOffset.Now;
        var ms = r.EndTime.Value - r.StartTime;
        var detail = string.IsNullOrWhiteSpace(r.Error) ? r.Message : r.Error;
        LdaLog.Info(
            $"{r.CatalogKey} {r.GenerationStatus} откат={r.RollbackStatus} запись={r.EventRecordId?.ToString() ?? "-"} {ms.TotalSeconds:0.0} с {detail}",
            "Run",
            r.ExecutionId);
        return r;
    }
}
