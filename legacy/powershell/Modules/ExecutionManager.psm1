#Requires -Version 5.1
Set-StrictMode -Version Latest

function Save-LdaExecutionState {
    param([Parameter(Mandatory)]$State)
    $path = Join-Path (Get-LdaStatePath -ExecutionId $State.ExecutionId) 'state.json'
    [System.IO.File]::WriteAllText($path, ($State | ConvertTo-Json -Depth 12), [System.Text.UTF8Encoding]::new($false))
}

function Start-LdaEventExecution {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Event,
        [hashtable]$Cancel,
        [scriptblock]$ProgressCallback,
        [switch]$ConfirmIrreversible,
        [switch]$DomainConsent,
        [switch]$SkipAuditInit
    )

    $executionId = New-LdaExecutionId
    $settings = Get-LdaSettings
    if (-not (Get-LdaGenerator -CatalogKey $Event.CatalogKey)) {
        Import-LdaGenerators | Out-Null
    }
    $startTime = Get-Date
    $os = Get-LdaOSInfo
    $marker = $executionId

    $state = [ordered]@{
        ExecutionId     = $executionId
        CatalogKey      = $Event.CatalogKey
        EventId         = $Event.EventId
        Provider        = $Event.Provider
        Channel         = $Event.Channel
        StartTime       = $startTime.ToString('o')
        EndTime         = $null
        Status          = 'PENDING'
        GenerationStatus = 'PENDING'
        RollbackStatus  = 'PENDING'
        EventRecordID   = $null
        Error           = $null
        Message         = $null
        Hostname        = $os.ComputerName
        OSVersion       = $os.OSVersion
        GenerationMethod = $Event.GenerationMethod
        NeedsRecovery   = $true
        Stage           = 'init'
    }
    Save-LdaExecutionState -State $state

    $notify = {
        param($stage, $status, $message)
        $state.Stage = $stage
        $state.Status = $status
        $state.Message = $message
        Save-LdaExecutionState -State $state
        if ($ProgressCallback) {
            & $ProgressCallback @{
                ExecutionId = $executionId
                CatalogKey  = $Event.CatalogKey
                EventId     = $Event.EventId
                Provider    = $Event.Provider
                Stage       = $stage
                Status      = $status
                Message     = $message
            }
        }
    }

    try {
        & $notify 'prepare' 'PREPARING' 'Проверка требований'

        if ($Cancel -and $Cancel.CancelRequested) {
            $state.GenerationStatus = 'SKIPPED'
            $state.Status = 'SKIPPED'
            $state.RollbackStatus = 'NOT_REQUIRED'
            $state.NeedsRecovery = $false
            $state.EndTime = (Get-Date).ToString('o')
            Save-LdaExecutionState -State $state
            return [pscustomobject]$state
        }

        if ($Event.SupportStatus -eq 'UNSUPPORTED') {
            $state.GenerationStatus = 'SKIPPED'
            $state.Status = 'SKIPPED'
            $state.Error = $Event.Limitations
            $state.Message = 'UNSUPPORTED — безопасная генерация невозможна'
            $state.RollbackStatus = 'NOT_REQUIRED'
            $state.NeedsRecovery = $false
            $state.EndTime = (Get-Date).ToString('o')
            Save-LdaExecutionState -State $state
            & $notify 'skip' 'SKIPPED' $state.Message
            return [pscustomobject]$state
        }

        if ($Event.SupportStatus -eq 'MANUAL') {
            $state.GenerationStatus = 'MANUAL_REQUIRED'
            $state.Status = 'MANUAL_REQUIRED'
            $state.Message = $Event.PlannedActions
            $state.RollbackStatus = 'NOT_REQUIRED'
            $state.NeedsRecovery = $false
            $state.EndTime = (Get-Date).ToString('o')
            Save-LdaExecutionState -State $state
            return [pscustomobject]$state
        }

        if ($Event.RequiresConfirmation -and -not $ConfirmIrreversible) {
            $state.GenerationStatus = 'SKIPPED'
            $state.Status = 'SKIPPED'
            $state.Message = 'Требуется подтверждение пользователя (requiresConfirmation)'
            $state.RollbackStatus = 'NOT_REQUIRED'
            $state.NeedsRecovery = $false
            $state.EndTime = (Get-Date).ToString('o')
            Save-LdaExecutionState -State $state
            return [pscustomobject]$state
        }

        $avail = Test-LdaEventAvailability -Event $Event -UpdateObject
        if ($Event.SupportStatus -eq 'NOT_AVAILABLE' -or -not $avail.Available) {
            $state.GenerationStatus = 'SKIPPED'
            $state.Status = 'SKIPPED'
            $state.Message = "NOT_AVAILABLE: $($avail.Notes)"
            $state.RollbackStatus = 'NOT_REQUIRED'
            $state.NeedsRecovery = $false
            $state.EndTime = (Get-Date).ToString('o')
            Save-LdaExecutionState -State $state
            return [pscustomobject]$state
        }

        $null = New-LdaRollbackJournal -ExecutionId $executionId

        # Audit policy (skipped when batch already prepared unique subcategories once)
        if (-not $SkipAuditInit -and $Event.AuditPolicy -and @($Event.AuditPolicy).Count -gt 0 -and (Test-LdaAdmin)) {
            try {
                $null = Initialize-LdaAuditForEvent -Event $Event -ExecutionId $executionId
                Register-LdaRollbackAction -ExecutionId $executionId -Type AuditPolicy -Target 'auditpol' -Marker $executionId
            }
            catch {
                Write-LdaLog -Level WARN -Message "Audit init: $($_.Exception.Message)" -ExecutionId $executionId
            }
        }

        & $notify 'generate' 'GENERATING' "Генерация $($Event.CatalogKey)"
        $genStart = Get-Date
        $watermark = Get-LdaEventWatermark -EventId $Event.EventId -Channel $Event.Channel
        $context = @{
            ExecutionId      = $executionId
            Event            = $Event
            Settings         = $settings
            StartTime        = $genStart
            StateDir         = Get-LdaStatePath -ExecutionId $executionId
            Marker           = $marker
            DomainConsent    = [bool]$DomainConsent
            RegisterRollback = {
                param($Type, $Arg2, $Arg3)
                if ($null -ne $Arg3) {
                    $target = [string]$Arg2
                    $data = $Arg3
                }
                else {
                    $data = $Arg2
                    $target = switch ($Type) {
                        'LocalUser' { [string]$data.Name }
                        'LocalGroup' { [string]$data.Name }
                        'ScheduledTask' { [string]$data.TaskName }
                        'Service' { [string]$data.ServiceName }
                        'FirewallRule' {
                            if ($data.Name) { [string]$data.Name } else { [string]$data.DisplayName }
                        }
                        'AuditPolicy' { 'auditpol' }
                        'File' { [string]$data.Path }
                        'RegistryValue' { [string]$data.Path }
                        default { $executionId }
                    }
                }
                Register-LdaRollbackAction -ExecutionId $executionId -Type $Type -Target $target -Data $data -Marker $executionId
            }
        }

        $genResult = Invoke-LdaEvent -Event $Event -Context $context
        $genStatus = if ($genResult.Status) { $genResult.Status } elseif ($genResult.Success) { 'GENERATED' } else { 'FAILED' }

        if ($genStatus -in @('SKIPPED', 'MANUAL_REQUIRED')) {
            $state.GenerationStatus = $genStatus
            $state.Status = $genStatus
            $state.Message = [string]$genResult.Message
            $state.Error = [string]$genResult.Error
        }
        elseif (-not $genResult.Success) {
            $state.GenerationStatus = 'FAILED'
            $state.Status = 'FAILED'
            $state.Error = [string]$genResult.Error
            $state.Message = [string]$genResult.Message
        }
        else {
            & $notify 'verify' 'VERIFYING' 'Ожидание события в Event Log'
            # Watermark снят до генерации — надёжнее фильтра по времени при рассинхроне часов
            $verify = Wait-LdaEvent -EventId $Event.EventId -Provider $Event.Provider -Channel $Event.Channel `
                -StartTime $genStart -MinRecordId $watermark -Cancel $Cancel
            if ($verify.Found) {
                $state.GenerationStatus = 'GENERATED'
                $state.Status = 'GENERATED'
                $state.EventRecordID = $verify.EventRecordID
                $state.Message = "Событие подтверждено. RecordId=$($verify.EventRecordID)"
            }
            elseif ($verify.TimedOut) {
                $state.GenerationStatus = 'TIMEOUT'
                $state.Status = 'TIMEOUT'
                $state.Message = 'Событие не появилось в пределах таймаута'
                $state.Error = 'TIMEOUT'
            }
            elseif ($verify.Cancelled) {
                $state.GenerationStatus = 'SKIPPED'
                $state.Status = 'SKIPPED'
                $state.Message = 'Отменено во время ожидания'
            }
            else {
                $state.GenerationStatus = 'FAILED'
                $state.Status = 'FAILED'
                $state.Message = 'Проверка Event Log не подтвердила событие'
            }
        }
    }
    catch {
        $state.GenerationStatus = 'FAILED'
        $state.Status = 'FAILED'
        $state.Error = $_.Exception.Message
        $state.Message = $_.Exception.Message
        Write-LdaLog -Level ERROR -Message $_.Exception.Message -ExecutionId $executionId
    }
    finally {
        # Always attempt rollback (do not overwrite GenerationStatus / Message via notify)
        try {
            if ($ProgressCallback) {
                & $ProgressCallback @{
                    ExecutionId = $executionId
                    CatalogKey  = $Event.CatalogKey
                    EventId     = $Event.EventId
                    Provider    = $Event.Provider
                    Stage       = 'rollback'
                    Status      = $state.GenerationStatus
                    Message     = 'Выполнение отката'
                }
            }
            if ($settings.rollback.enabled) {
                $rb = Invoke-LdaRollback -ExecutionId $executionId
                $state.RollbackStatus = $rb.Status
                if ($rb.Status -eq 'ROLLBACK_FAILED') {
                    $state.NeedsRecovery = $true
                }
                else {
                    $state.NeedsRecovery = $false
                }
            }
            else {
                $state.RollbackStatus = 'SKIPPED'
                $state.NeedsRecovery = $true
            }
        }
        catch {
            $state.RollbackStatus = 'ROLLBACK_FAILED'
            $state.NeedsRecovery = $true
            Write-LdaLog -Level ERROR -Message "Rollback error: $($_.Exception.Message)" -ExecutionId $executionId
        }
        $state.EndTime = (Get-Date).ToString('o')
        # Keep overall Status reflecting generation outcome primarily
        if ($state.Status -eq 'ROLLBACK') {
            $state.Status = $state.GenerationStatus
        }
        Save-LdaExecutionState -State $state
        & $notify 'done' $state.Status $state.Message
    }

    return [pscustomobject]$state
}

function Start-LdaBatchExecution {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object[]]$Events,
        [hashtable]$Cancel,
        [scriptblock]$ProgressCallback,
        [switch]$ConfirmIrreversible,
        [switch]$DomainConsent
    )
    if (-not $Cancel) { $Cancel = @{ CancelRequested = $false } }
    $settings = Get-LdaSettings
    $batchId = New-LdaExecutionId
    $total = @($Events).Count
    $eventList = @($Events)

    $maxParallel = 1
    try {
        if ($settings.execution.PSObject.Properties['maxParallel']) {
            $maxParallel = [int]$settings.execution.maxParallel
        }
    }
    catch { }
    if ($maxParallel -lt 1) { $maxParallel = 1 }
    if ($maxParallel -gt 3) { $maxParallel = 3 }

    $stopOnError = $false
    try { $stopOnError = [bool]$settings.execution.stopOnError } catch { }
    $delay = 0
    try { $delay = [int]$settings.execution.delayBetweenEventsMs } catch { }

    $resultsByIndex = @{}
    $completed = 0

    # One-shot audit prep for the whole batch (avoids N× auditpol races in parallel)
    $batchAudit = $null
    try {
        $batchAudit = Initialize-LdaAuditForBatch -Events $eventList -BatchId $batchId
    }
    catch {
        Write-LdaLog -Level WARN -Message "Batch audit prep: $($_.Exception.Message)" -ExecutionId $batchId
    }
    $skipAudit = [bool]($batchAudit -and -not $batchAudit.Skipped)

    if ($maxParallel -le 1 -or $total -le 1) {
        for ($i = 0; $i -lt $total; $i++) {
            $e = $eventList[$i]
            $idx = $i + 1
            if ($Cancel.CancelRequested) {
                $resultsByIndex[$i] = [pscustomobject]@{
                    ExecutionId      = $null
                    CatalogKey       = $e.CatalogKey
                    EventId          = $e.EventId
                    Provider         = $e.Provider
                    GenerationStatus = 'SKIPPED'
                    RollbackStatus   = 'NOT_REQUIRED'
                    Message          = 'Пропущено из-за отмены'
                }
                continue
            }
            if ($ProgressCallback) {
                & $ProgressCallback @{
                    BatchId = $batchId; Index = $idx; Total = $total
                    CatalogKey = $e.CatalogKey; EventId = $e.EventId; Provider = $e.Provider; Channel = $e.Channel
                    NameRu = $(if ($e.PSObject.Properties['NameRu']) { $e.NameRu } else { '' })
                    Stage = 'batch'; Status = 'GENERATING'
                    Message = "Событие $idx из ${total}: $($e.CatalogKey)"
                    Result = $null
                }
            }
            $r = Start-LdaEventExecution -Event $e -Cancel $Cancel -ProgressCallback $ProgressCallback `
                -ConfirmIrreversible:$ConfirmIrreversible -DomainConsent:$DomainConsent -SkipAuditInit:$skipAudit
            $resultsByIndex[$i] = $r
            $completed++
            if ($ProgressCallback) {
                & $ProgressCallback @{
                    BatchId = $batchId; Index = $idx; Total = $total
                    CatalogKey = $e.CatalogKey; EventId = $e.EventId; Provider = $e.Provider; Channel = $e.Channel
                    NameRu = $(if ($e.PSObject.Properties['NameRu']) { $e.NameRu } else { '' })
                    Stage = 'done-item'; Status = $r.GenerationStatus; Message = [string]$r.Message; Result = $r
                }
            }
            if ($delay -gt 0) { Start-Sleep -Milliseconds $delay }
            if ($stopOnError -and $r.GenerationStatus -in @('FAILED', 'TIMEOUT')) { break }
        }
    }
    else {
        Write-LdaLog -Level INFO -Message "Parallel batch: max $maxParallel concurrent (of $total)"
        $root = Get-LdaRoot
        $moduleNames = @(
            'Core', 'EventCatalog', 'EventVerifier', 'AuditManager', 'RollbackManager',
            'ADManager', 'SystemManager', 'EventGenerator', 'ExecutionManager', 'ReportManager', 'UpdateManager'
        )

        # Shared InitialSessionState: modules load once per pooled runspace (not per event)
        $iss = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
        foreach ($m in $moduleNames) {
            $mp = Join-Path $root "Modules\$m.psm1"
            if (Test-Path -LiteralPath $mp) {
                [void]$iss.ImportPSModule($mp)
            }
        }
        $iss.Variables.Add((New-Object System.Management.Automation.Runspaces.SessionStateVariableEntry(
                    'LdaParallelRoot', $root, 'Lda root for parallel workers'))) | Out-Null
        $startup = @"
Set-Location -LiteralPath '$($root.Replace("'", "''"))'
Initialize-LdaEnvironment -RootPath '$($root.Replace("'", "''"))' | Out-Null
Import-LdaGenerators | Out-Null
"@
        $iss.StartupScripts.Add($startup) | Out-Null

        $pool = [runspacefactory]::CreateRunspacePool(1, $maxParallel, $iss, $Host)
        $pool.ApartmentState = 'MTA'
        $pool.Open()
        $jobs = [System.Collections.Generic.List[object]]::new()
        $next = 0
        $failedHard = $false

        while ($next -lt $total -or $jobs.Count -gt 0) {
            if ($Cancel.CancelRequested) {
                foreach ($j in @($jobs)) {
                    try { $j.PowerShell.Stop() } catch { }
                }
                for ($k = $next; $k -lt $total; $k++) {
                    if (-not $resultsByIndex.ContainsKey($k)) {
                        $ev = $eventList[$k]
                        $resultsByIndex[$k] = [pscustomobject]@{
                            ExecutionId = $null; CatalogKey = $ev.CatalogKey; EventId = $ev.EventId
                            Provider = $ev.Provider; GenerationStatus = 'SKIPPED'
                            RollbackStatus = 'NOT_REQUIRED'; Message = 'Пропущено из-за отмены'
                        }
                    }
                }
                break
            }

            if ($failedHard) {
                for ($k = $next; $k -lt $total; $k++) {
                    $ev = $eventList[$k]
                    $resultsByIndex[$k] = [pscustomobject]@{
                        ExecutionId = $null; CatalogKey = $ev.CatalogKey; EventId = $ev.EventId
                        Provider = $ev.Provider; GenerationStatus = 'SKIPPED'
                        RollbackStatus = 'NOT_REQUIRED'; Message = 'Пропущено: stopOnError'
                    }
                }
                break
            }

            while ($jobs.Count -lt $maxParallel -and $next -lt $total -and -not $Cancel.CancelRequested -and -not $failedHard) {
                $e = $eventList[$next]
                $idx = $next + 1
                $index0 = $next
                $next++

                if ($ProgressCallback) {
                    & $ProgressCallback @{
                        BatchId = $batchId; Index = $idx; Total = $total
                        CatalogKey = $e.CatalogKey; EventId = $e.EventId; Provider = $e.Provider; Channel = $e.Channel
                        NameRu = $(if ($e.PSObject.Properties['NameRu']) { $e.NameRu } else { '' })
                        Stage = 'batch'; Status = 'GENERATING'
                        Message = "[parallel] Событие $idx из $total (до $maxParallel одновременно)"
                        Result = $null
                    }
                }

                $ps = [powershell]::Create()
                $ps.RunspacePool = $pool
                [void]$ps.AddScript({
                        param($EventObj, $CancelObj, $Confirm, $DomainConsentFlag, $SkipAudit)
                        return Start-LdaEventExecution -Event $EventObj -Cancel $CancelObj `
                            -ConfirmIrreversible:$Confirm -DomainConsent:$DomainConsentFlag -SkipAuditInit:$SkipAudit
                    }).AddArgument($e).AddArgument($Cancel).AddArgument([bool]$ConfirmIrreversible).AddArgument([bool]$DomainConsent).AddArgument([bool]$skipAudit)

                $handle = $ps.BeginInvoke()
                $jobs.Add([pscustomobject]@{
                        PowerShell = $ps
                        Handle     = $handle
                        Index0     = $index0
                        Index      = $idx
                        Event      = $e
                    }) | Out-Null
            }

            $doneJobs = @($jobs | Where-Object { $_.Handle.IsCompleted })
            if (@($doneJobs).Count -eq 0) {
                Start-Sleep -Milliseconds 150
                continue
            }

            foreach ($j in $doneJobs) {
                $r = $null
                try {
                    $r = $j.PowerShell.EndInvoke($j.Handle)
                    if ($r -is [System.Array]) { $r = $r | Select-Object -Last 1 }
                }
                catch {
                    $r = [pscustomobject]@{
                        CatalogKey = $j.Event.CatalogKey; EventId = $j.Event.EventId; Provider = $j.Event.Provider
                        GenerationStatus = 'FAILED'; RollbackStatus = 'NOT_REQUIRED'
                        Message = $_.Exception.Message; Error = $_.Exception.Message
                    }
                }
                finally {
                    try { $j.PowerShell.Dispose() } catch { }
                    [void]$jobs.Remove($j)
                }

                $resultsByIndex[$j.Index0] = $r
                $completed++
                if ($ProgressCallback) {
                    & $ProgressCallback @{
                        BatchId = $batchId; Index = $j.Index; Total = $total
                        CatalogKey = $j.Event.CatalogKey; EventId = $j.Event.EventId
                        Provider = $j.Event.Provider; Channel = $j.Event.Channel
                        NameRu = $(if ($j.Event.PSObject.Properties['NameRu']) { $j.Event.NameRu } else { '' })
                        Stage = 'done-item'; Status = $r.GenerationStatus
                        Message = [string]$r.Message; Result = $r
                    }
                }
                if ($stopOnError -and $r.GenerationStatus -in @('FAILED', 'TIMEOUT')) {
                    $failedHard = $true
                    $Cancel.CancelRequested = $true
                }
                if ($delay -gt 0) { Start-Sleep -Milliseconds $delay }
            }
        }

        foreach ($j in @($jobs)) {
            try { $j.PowerShell.Stop(); $j.PowerShell.Dispose() } catch { }
        }
        $pool.Close()
        $pool.Dispose()
    }

    # Restore batch-level audit snapshot after all workers finished
    if ($skipAudit) {
        try {
            $null = Restore-LdaAuditSnapshot -ExecutionId $batchId
            Write-LdaLog -Level INFO -Message 'Batch audit policy restored' -ExecutionId $batchId
        }
        catch {
            Write-LdaLog -Level WARN -Message "Batch audit restore: $($_.Exception.Message)" -ExecutionId $batchId
        }
    }

    $results = @()
    for ($i = 0; $i -lt $total; $i++) {
        if ($resultsByIndex.ContainsKey($i)) { $results += $resultsByIndex[$i] }
    }

    $reportDir = $null
    try {
        $reportDir = Export-LdaReport -Results $results -BatchId $batchId
    }
    catch {
        Write-LdaLog -Level WARN -Message "Report export failed: $($_.Exception.Message)"
    }

    return [pscustomobject]@{
        BatchId         = $batchId
        Results         = $results
        ReportDirectory = $reportDir
        MaxParallel     = $maxParallel
        Generated       = @($results | Where-Object { $_.GenerationStatus -eq 'GENERATED' }).Count
        Failed          = @($results | Where-Object { $_.GenerationStatus -in @('FAILED', 'TIMEOUT') }).Count
        Skipped         = @($results | Where-Object { $_.GenerationStatus -in @('SKIPPED', 'MANUAL_REQUIRED') }).Count
        RollbackFailed  = @($results | Where-Object { $_.RollbackStatus -eq 'ROLLBACK_FAILED' }).Count
    }
}

Export-ModuleMember -Function @(
    'Start-LdaEventExecution',
    'Start-LdaBatchExecution',
    'Save-LdaExecutionState'
)
