#Requires -Version 5.1
Set-StrictMode -Version Latest

function Get-LdaEventWatermark {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][int]$EventId,
        [Parameter(Mandatory)][string]$Channel
    )
    try {
        $latest = Get-WinEvent -FilterHashtable @{ LogName = $Channel; Id = $EventId } -MaxEvents 1 -ErrorAction SilentlyContinue
        if ($latest) { return [long]$latest.RecordId }
    }
    catch { }
    try {
        $latest = Get-WinEvent -LogName $Channel -MaxEvents 1 -ErrorAction SilentlyContinue
        if ($latest) { return [long]$latest.RecordId }
    }
    catch { }
    return [long]0
}

function Confirm-LdaEvent {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][int]$EventId,
        [Parameter(Mandatory)][string]$Provider,
        [Parameter(Mandatory)][string]$Channel,
        [Parameter(Mandatory)][datetime]$StartTime,
        [string]$Marker,
        [long]$MinRecordId = 0,
        [int]$MaxEvents
    )

    $empty = [pscustomobject]@{
        Found         = $false
        EventRecordID = $null
        TimeCreated   = $null
        ProviderName  = $null
        LogName       = $null
        Message       = $null
        Computer      = $null
    }

    try {
        $settings = Get-LdaSettings
        if (-not $MaxEvents -or $MaxEvents -le 0) {
            $MaxEvents = 100
            try {
                $configured = [int]$settings.verifier.maxEventsToScan
                if ($configured -gt 0) { $MaxEvents = $configured }
            }
            catch { }
        }

        $raw = @()
        try {
            $raw = @(Get-WinEvent -FilterHashtable @{ LogName = $Channel; Id = $EventId } -MaxEvents $MaxEvents -ErrorAction Stop)
        }
        catch {
            try {
                $raw = @(Get-WinEvent -LogName $Channel -MaxEvents ($MaxEvents * 2) -ErrorAction SilentlyContinue |
                    Where-Object { $_.Id -eq $EventId })
            }
            catch { $raw = @() }
        }

        if (@($raw).Count -eq 0) { return $empty }

        # Prefer RecordId watermark — Event Log TimeCreated can diverge from Get-Date (clock skew / retained logs)
        $events = @($raw | Where-Object {
                $_ -and
                (
                    ($MinRecordId -gt 0 -and [long]$_.RecordId -gt $MinRecordId) -or
                    ($MinRecordId -le 0 -and $_.TimeCreated -ge $StartTime.AddSeconds(-5))
                ) -and
                (
                    -not $Provider -or
                    $_.ProviderName -eq $Provider -or
                    $_.ProviderName -like $Provider -or
                    ($Provider -eq 'Application' -and $_.ProviderName -in @('Application', 'LDA'))
                )
            })

        if ($Marker) {
            $marked = @()
            foreach ($ev in $events) {
                $hitMarker = $false
                if ($ev.Message -and $ev.Message.Contains($Marker)) { $hitMarker = $true }
                if (-not $hitMarker) {
                    try {
                        $props = ($ev.Properties | ForEach-Object { [string]$_.Value }) -join ' '
                        if ($props -and $props.Contains($Marker)) { $hitMarker = $true }
                    }
                    catch { }
                }
                if ($hitMarker) { $marked += $ev }
            }
            if (@($marked).Count -gt 0) { $events = $marked }
        }

        if (@($events).Count -eq 0) { return $empty }

        $hit = $events | Sort-Object RecordId -Descending | Select-Object -First 1
        $msg = $null
        try { $msg = [string]$hit.Message } catch { }
        if ($msg -and $msg.Length -gt 500) { $msg = $msg.Substring(0, 500) }

        return [pscustomobject]@{
            Found         = $true
            EventRecordID = $hit.RecordId
            TimeCreated   = $hit.TimeCreated
            ProviderName  = $hit.ProviderName
            LogName       = $hit.LogName
            Message       = $msg
            Computer      = $hit.MachineName
        }
    }
    catch {
        Write-LdaLog -Level WARN -Message "Confirm-LdaEvent: $($_.Exception.Message)"
        return $empty
    }
}

function Wait-LdaEvent {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][int]$EventId,
        [Parameter(Mandatory)][string]$Provider,
        [Parameter(Mandatory)][string]$Channel,
        [Parameter(Mandatory)][datetime]$StartTime,
        [string]$Marker,
        [long]$MinRecordId = 0,
        [int]$TimeoutSeconds,
        [int]$PollIntervalMs,
        [hashtable]$Cancel
    )

    $settings = Get-LdaSettings
    if (-not $TimeoutSeconds -or $TimeoutSeconds -le 0) {
        $TimeoutSeconds = 15
        try {
            $t = [int]$settings.verifier.timeoutSeconds
            if ($t -gt 0) { $TimeoutSeconds = $t }
        }
        catch { }
    }
    if (-not $PollIntervalMs -or $PollIntervalMs -le 0) {
        $PollIntervalMs = 500
        try {
            $p = [int]$settings.verifier.pollIntervalMs
            if ($p -gt 0) { $PollIntervalMs = $p }
        }
        catch { }
    }

    if ($MinRecordId -le 0) {
        $MinRecordId = Get-LdaEventWatermark -EventId $EventId -Channel $Channel
    }

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    do {
        if ($Cancel -is [hashtable] -and $Cancel.ContainsKey('CancelRequested') -and $Cancel['CancelRequested']) {
            return [pscustomobject]@{
                Found         = $false
                TimedOut      = $false
                Cancelled     = $true
                EventRecordID = $null
            }
        }

        $result = Confirm-LdaEvent -EventId $EventId -Provider $Provider -Channel $Channel `
            -StartTime $StartTime -Marker $Marker -MinRecordId $MinRecordId
        if ($result -and $result.Found) {
            return [pscustomobject]@{
                Found         = $true
                TimedOut      = $false
                Cancelled     = $false
                EventRecordID = $result.EventRecordID
                TimeCreated   = $result.TimeCreated
                ProviderName  = $result.ProviderName
                LogName       = $result.LogName
                Message       = $result.Message
                Computer      = $result.Computer
            }
        }
        Start-Sleep -Milliseconds $PollIntervalMs
    } while ((Get-Date) -lt $deadline)

    return [pscustomobject]@{
        Found         = $false
        TimedOut      = $true
        Cancelled     = $false
        EventRecordID = $null
        TimeCreated   = $null
        ProviderName  = $null
        LogName       = $null
        Message       = $null
        Computer      = $null
    }
}

Export-ModuleMember -Function @('Confirm-LdaEvent', 'Wait-LdaEvent', 'Get-LdaEventWatermark')
