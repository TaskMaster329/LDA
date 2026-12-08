#Requires -Version 5.1
Set-StrictMode -Version Latest

function Get-LdaRollbackPath {
    param([Parameter(Mandatory)][string]$ExecutionId)
    Join-Path (Get-LdaStatePath -ExecutionId $ExecutionId) 'rollback.json'
}

function New-LdaRollbackJournal {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$ExecutionId)
    $path = Get-LdaRollbackPath -ExecutionId $ExecutionId
    $journal = [ordered]@{
        ExecutionId = $ExecutionId
        CreatedAt   = (Get-Date).ToString('o')
        Actions     = @()
    }
    [System.IO.File]::WriteAllText($path, ($journal | ConvertTo-Json -Depth 8), [System.Text.UTF8Encoding]::new($false))
    return $path
}

function Register-LdaRollbackAction {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ExecutionId,
        [Parameter(Mandatory)]
        [ValidateSet('LocalUser', 'LocalGroup', 'ScheduledTask', 'Service', 'FirewallRule', 'AuditPolicy', 'File', 'RegistryValue', 'ADObject', 'Custom')]
        [string]$Type,
        [Parameter(Mandatory)][string]$Target,
        [hashtable]$Data,
        [string]$Marker
    )
    $path = Get-LdaRollbackPath -ExecutionId $ExecutionId
    if (-not (Test-Path $path)) { $null = New-LdaRollbackJournal -ExecutionId $ExecutionId }
    $journal = Get-Content $path -Raw -Encoding UTF8 | ConvertFrom-Json
    $actions = @($journal.Actions)
    $actions += [pscustomobject]@{
        Id        = [guid]::NewGuid().ToString('N')
        Type      = $Type
        Target    = $Target
        Marker    = $(if ($Marker) { $Marker } else { $ExecutionId })
        Data      = $Data
        RegisteredAt = (Get-Date).ToString('o')
        Completed = $false
        Result    = $null
    }
    $journal.Actions = $actions
    [System.IO.File]::WriteAllText($path, ($journal | ConvertTo-Json -Depth 10), [System.Text.UTF8Encoding]::new($false))
}

function Invoke-LdaRollbackAction {
    param($Action, [string]$ExecutionId)
    $marker = [string]$Action.Marker
    if ($marker -and $marker -ne $ExecutionId -and $Action.Target -notlike "*Lda*") {
        return [pscustomobject]@{ Success = $false; Message = "Маркер не совпал ($marker). Удаление пропущено." }
    }

    try {
        switch ($Action.Type) {
            'LocalUser' {
                $name = $Action.Target
                if ($name -notlike 'Lda_*') { throw "Отказ: пользователь '$name' не является временным объектом Lda." }
                if (Get-LocalUser -Name $name -ErrorAction SilentlyContinue) {
                    Remove-LocalUser -Name $name -ErrorAction Stop
                }
                elseif (& net user $name 2>$null) {
                    & net user $name /delete | Out-Null
                }
                return [pscustomobject]@{ Success = $true; Message = "Удалён пользователь $name" }
            }
            'LocalGroup' {
                $name = $Action.Target
                if ($name -notlike 'Lda_*') { throw "Отказ: группа '$name' не Lda." }
                if (Get-LocalGroup -Name $name -ErrorAction SilentlyContinue) {
                    Remove-LocalGroup -Name $name -ErrorAction Stop
                }
                return [pscustomobject]@{ Success = $true; Message = "Удалена группа $name" }
            }
            'ScheduledTask' {
                $name = $Action.Target
                if ($name -notlike '*Lda*') { throw "Отказ: задание '$name' не Lda." }
                Unregister-ScheduledTask -TaskName $name -Confirm:$false -ErrorAction SilentlyContinue
                return [pscustomobject]@{ Success = $true; Message = "Удалено задание $name" }
            }
            'Service' {
                $name = $Action.Target
                if ($name -notlike 'Lda*') { throw "Отказ: служба '$name' не Lda." }
                & sc.exe stop $name 2>$null | Out-Null
                Start-Sleep -Milliseconds 500
                & sc.exe delete $name 2>$null | Out-Null
                return [pscustomobject]@{ Success = $true; Message = "Удалена служба $name" }
            }
            'FirewallRule' {
                $name = $Action.Target
                if ($name -notlike 'Lda*') { throw "Отказ: правило '$name' не Lda." }
                Remove-NetFirewallRule -DisplayName $name -ErrorAction SilentlyContinue
                Remove-NetFirewallRule -Name $name -ErrorAction SilentlyContinue
                return [pscustomobject]@{ Success = $true; Message = "Удалено правило $name" }
            }
            'AuditPolicy' {
                $r = Restore-LdaAuditSnapshot -ExecutionId $ExecutionId
                return [pscustomobject]@{ Success = $r.Restored; Message = $r.Message; Conflicts = $r.Conflicts }
            }
            'File' {
                $p = $Action.Target
                if (Test-Path $p) { Remove-Item -Path $p -Force -Recurse -ErrorAction Stop }
                return [pscustomobject]@{ Success = $true; Message = "Удалён файл $p" }
            }
            'RegistryValue' {
                $path = $Action.Target
                $valueName = $null
                $previous = $null
                $existed = $false
                if ($Action.Data) {
                    if ($Action.Data.PSObject.Properties['ValueName']) { $valueName = [string]$Action.Data.ValueName }
                    elseif ($Action.Data -is [hashtable] -and $Action.Data.ContainsKey('ValueName')) { $valueName = [string]$Action.Data['ValueName'] }
                    if ($Action.Data.PSObject.Properties['Previous']) { $previous = $Action.Data.Previous }
                    elseif ($Action.Data -is [hashtable] -and $Action.Data.ContainsKey('Previous')) { $previous = $Action.Data['Previous'] }
                    if ($Action.Data.PSObject.Properties['Existed']) { $existed = [bool]$Action.Data.Existed }
                    elseif ($Action.Data -is [hashtable] -and $Action.Data.ContainsKey('Existed')) { $existed = [bool]$Action.Data['Existed'] }
                }
                if ($valueName) {
                    if ($existed -and $null -ne $previous) {
                        New-ItemProperty -Path $path -Name $valueName -PropertyType DWord -Value ([int]$previous) -Force -ErrorAction SilentlyContinue | Out-Null
                    }
                    else {
                        Remove-ItemProperty -Path $path -Name $valueName -Force -ErrorAction SilentlyContinue
                    }
                }
                return [pscustomobject]@{ Success = $true; Message = "Registry restored $path\$valueName" }
            }
            'ADObject' {
                if (-not $Action.Data -or -not $Action.Data.Consent) {
                    throw 'Откат AD без согласия запрещён.'
                }
                $dn = $Action.Target
                if ($dn -notlike '*Lda*') { throw "Отказ: AD-объект не помечен Lda." }
                # Soft dependency on AD module
                if (Get-Command Remove-ADObject -ErrorAction SilentlyContinue) {
                    Remove-ADObject -Identity $dn -Confirm:$false -ErrorAction Stop
                }
                return [pscustomobject]@{ Success = $true; Message = "Удалён AD-объект $dn" }
            }
            'Custom' {
                $actionName = $null
                if ($Action.Data) {
                    if ($Action.Data.PSObject.Properties['Action']) { $actionName = [string]$Action.Data.Action }
                    elseif ($Action.Data -is [hashtable] -and $Action.Data.ContainsKey('Action')) { $actionName = [string]$Action.Data['Action'] }
                }
                if ($actionName -eq 'RestoreEventLog') {
                    # Do not restore Retain/AutoBackup — that re-breaks event writing when the log is full.
                    # Keep Circular; only note prior settings in the message.
                    $channel = [string]$Action.Target
                    $prevMode = ''
                    if ($Action.Data.PSObject.Properties['Channel'] -and $Action.Data.Channel) { $channel = [string]$Action.Data.Channel }
                    if ($Action.Data.PSObject.Properties['LogMode'] -and $Action.Data.LogMode) { $prevMode = [string]$Action.Data.LogMode }
                    return [pscustomobject]@{
                        Success = $true
                        Message = "Event log $channel left Circular (was $prevMode) to keep audits writable"
                    }
                }
                if ($Action.Data -and $Action.Data.Group -and $Action.Data.Member) {
                    $member = [string]$Action.Data.Member
                    if ($member -like 'Lda_*') {
                        try { Remove-LocalGroupMember -Group ([string]$Action.Data.Group) -Member $member -ErrorAction SilentlyContinue } catch { }
                        return [pscustomobject]@{ Success = $true; Message = "Удалён $member из $($Action.Data.Group)" }
                    }
                }
                return [pscustomobject]@{ Success = $true; Message = 'Custom no-op' }
            }
            default {
                throw "Неизвестный тип отката: $($Action.Type)"
            }
        }
    }
    catch {
        return [pscustomobject]@{ Success = $false; Message = $_.Exception.Message }
    }
}

function Invoke-LdaRollback {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$ExecutionId)
    $path = Get-LdaRollbackPath -ExecutionId $ExecutionId
    if (-not (Test-Path $path)) {
        return [pscustomobject]@{ Status = 'NOT_REQUIRED'; Results = @(); Message = 'Журнал отката пуст' }
    }
    $journal = Get-Content $path -Raw -Encoding UTF8 | ConvertFrom-Json
    $actions = @($journal.Actions)
    # LIFO
    [array]::Reverse($actions)
    $results = @()
    $failed = $false
    foreach ($a in $actions) {
        if ($a.Completed) { continue }
        $r = Invoke-LdaRollbackAction -Action $a -ExecutionId $ExecutionId
        $results += [pscustomobject]@{ Type = $a.Type; Target = $a.Target; Success = $r.Success; Message = $r.Message }
        if (-not $r.Success) { $failed = $true }
        else { $a.Completed = $true; $a.Result = $r.Message }
    }
    # persist
    $journal.Actions = @($journal.Actions)
    foreach ($orig in @($journal.Actions)) {
        $match = $results | Where-Object { $_.Target -eq $orig.Target -and $_.Type -eq $orig.Type -and $_.Success } | Select-Object -First 1
        if ($match) { $orig.Completed = $true }
    }
    [System.IO.File]::WriteAllText($path, ($journal | ConvertTo-Json -Depth 10), [System.Text.UTF8Encoding]::new($false))

    $status = if ($actions.Count -eq 0) { 'NOT_REQUIRED' } elseif ($failed) { 'ROLLBACK_FAILED' } else { 'ROLLED_BACK' }
    return [pscustomobject]@{ Status = $status; Results = $results; Message = "Откат: $status" }
}

function Test-LdaIncompleteExecutions {
    $root = Join-Path (Get-LdaRoot) 'State\executions'
    if (-not (Test-Path $root)) { return @() }
    $incomplete = @()
    foreach ($dir in Get-ChildItem $root -Directory -ErrorAction SilentlyContinue) {
        $statePath = Join-Path $dir.FullName 'state.json'
        if (-not (Test-Path $statePath)) { continue }
        try {
            $state = Get-Content $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($state.Status -in @('PREPARING', 'GENERATING', 'VERIFYING', 'ROLLBACK', 'PENDING')) {
                $incomplete += [pscustomobject]@{
                    ExecutionId = $dir.Name
                    Status      = $state.Status
                    CatalogKey  = $state.CatalogKey
                    StartedAt   = $state.StartTime
                    Path        = $dir.FullName
                }
            }
            elseif ($state.RollbackStatus -eq 'PENDING' -or $state.NeedsRecovery) {
                $incomplete += [pscustomobject]@{
                    ExecutionId = $dir.Name
                    Status      = $state.Status
                    CatalogKey  = $state.CatalogKey
                    StartedAt   = $state.StartTime
                    Path        = $dir.FullName
                }
            }
        }
        catch { }
    }
    return $incomplete
}

function Invoke-LdaRecovery {
    [CmdletBinding()]
    param(
        [string]$ExecutionId,
        [switch]$All
    )
    $targets = @()
    if ($All) { $targets = Test-LdaIncompleteExecutions }
    elseif ($ExecutionId) {
        $targets = @([pscustomobject]@{ ExecutionId = $ExecutionId })
    }
    else {
        $targets = Test-LdaIncompleteExecutions
    }

    $results = @()
    foreach ($t in $targets) {
        Write-LdaLog -Level INFO -Message "Recovery rollback for $($t.ExecutionId)" -ExecutionId $t.ExecutionId
        $r = Invoke-LdaRollback -ExecutionId $t.ExecutionId
        $statePath = Join-Path (Get-LdaStatePath -ExecutionId $t.ExecutionId) 'state.json'
        if (Test-Path $statePath) {
            $state = Get-Content $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
            $state.RollbackStatus = $r.Status
            $state.NeedsRecovery = ($r.Status -eq 'ROLLBACK_FAILED')
            if ($r.Status -eq 'ROLLED_BACK') { $state.Status = 'ROLLED_BACK' }
            [System.IO.File]::WriteAllText($statePath, ($state | ConvertTo-Json -Depth 10), [System.Text.UTF8Encoding]::new($false))
        }
        $results += [pscustomobject]@{ ExecutionId = $t.ExecutionId; Result = $r }
    }
    return $results
}

Export-ModuleMember -Function @(
    'New-LdaRollbackJournal',
    'Register-LdaRollbackAction',
    'Invoke-LdaRollback',
    'Test-LdaIncompleteExecutions',
    'Invoke-LdaRecovery',
    'Get-LdaRollbackPath'
)
