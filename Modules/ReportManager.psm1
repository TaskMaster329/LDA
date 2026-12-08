#Requires -Version 5.1
Set-StrictMode -Version Latest

function Get-LdaSafeProp {
    param($Object, [string]$Name, $Default = $null)
    if ($null -eq $Object) { return $Default }
    if ($Object -is [hashtable]) {
        if ($Object.ContainsKey($Name)) { return $Object[$Name] }
        return $Default
    }
    $prop = $Object.PSObject.Properties[$Name]
    if ($prop) { return $prop.Value }
    return $Default
}

function Export-LdaReport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object[]]$Results,
        [string]$BatchId,
        [string]$OutputDir
    )
    $root = Get-LdaRoot
    $settings = Get-LdaSettings
    if (-not $OutputDir) {
        $base = Join-Path $root ([string]$settings.reports.outputDir)
        if (-not $base) { $base = Join-Path $root 'Reports' }
        $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
        $OutputDir = Join-Path $base $stamp
    }
    if (-not (Test-Path $OutputDir)) { New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null }
    if (-not $BatchId) { $BatchId = New-LdaExecutionId }

    $os = Get-LdaOSInfo
    $end = Get-Date
    $list = @($Results)
    $firstStart = $null
    if ($list.Count -gt 0) { $firstStart = Get-LdaSafeProp -Object $list[0] -Name 'StartTime' }

    $jsonObj = [ordered]@{
        BatchId   = $BatchId
        Hostname  = $os.ComputerName
        OSVersion = $os.OSVersion
        StartTime = $firstStart
        EndTime   = $end.ToString('o')
        Summary   = @{
            Total          = $list.Count
            Generated      = @($list | Where-Object { (Get-LdaSafeProp $_ 'GenerationStatus') -eq 'GENERATED' }).Count
            Failed         = @($list | Where-Object { (Get-LdaSafeProp $_ 'GenerationStatus') -in @('FAILED', 'TIMEOUT') }).Count
            Skipped        = @($list | Where-Object { (Get-LdaSafeProp $_ 'GenerationStatus') -in @('SKIPPED', 'MANUAL_REQUIRED') }).Count
            RollbackFailed = @($list | Where-Object { (Get-LdaSafeProp $_ 'RollbackStatus') -eq 'ROLLBACK_FAILED' }).Count
        }
        Results = $list
    }
    $jsonPath = Join-Path $OutputDir 'report.json'
    [System.IO.File]::WriteAllText($jsonPath, ($jsonObj | ConvertTo-Json -Depth 12), [System.Text.UTF8Encoding]::new($false))

    $csvPath = Join-Path $OutputDir 'report.csv'
    $rows = foreach ($r in $list) {
        [pscustomobject]@{
            ExecutionID      = Get-LdaSafeProp $r 'ExecutionId'
            Hostname         = $(if (Get-LdaSafeProp $r 'Hostname') { Get-LdaSafeProp $r 'Hostname' } else { $os.ComputerName })
            EventID          = Get-LdaSafeProp $r 'EventId'
            Provider         = Get-LdaSafeProp $r 'Provider'
            Channel          = Get-LdaSafeProp $r 'Channel'
            GenerationMethod = Get-LdaSafeProp $r 'GenerationMethod'
            EventRecordID    = Get-LdaSafeProp $r 'EventRecordID'
            GenerationStatus = Get-LdaSafeProp $r 'GenerationStatus'
            RollbackStatus   = Get-LdaSafeProp $r 'RollbackStatus'
            Timestamp        = $(if (Get-LdaSafeProp $r 'EndTime') { Get-LdaSafeProp $r 'EndTime' } else { $end.ToString('o') })
            Error            = Get-LdaSafeProp $r 'Error'
        }
    }
    $rows | Export-Csv -Path $csvPath -NoTypeInformation -Encoding UTF8

    $txtPath = Join-Path $OutputDir 'report.txt'
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('Lda — отчёт о генерации событий Windows')
    [void]$sb.AppendLine("BatchId: $BatchId")
    [void]$sb.AppendLine("Хост: $($os.ComputerName)")
    [void]$sb.AppendLine("ОС: $($os.OSName) ($($os.OSVersion))")
    [void]$sb.AppendLine("Время формирования: $($end.ToString('yyyy-MM-dd HH:mm:ss'))")
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('=== Статистика ===')
    [void]$sb.AppendLine("Всего: $($list.Count)")
    [void]$sb.AppendLine("Успешно (GENERATED): $($jsonObj.Summary.Generated)")
    [void]$sb.AppendLine("Ошибки/таймауты: $($jsonObj.Summary.Failed)")
    [void]$sb.AppendLine("Пропущено/ручные: $($jsonObj.Summary.Skipped)")
    [void]$sb.AppendLine("Ошибки отката: $($jsonObj.Summary.RollbackFailed)")
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('=== Успешные ===')
    foreach ($r in ($list | Where-Object { (Get-LdaSafeProp $_ 'GenerationStatus') -eq 'GENERATED' })) {
        [void]$sb.AppendLine("  $(Get-LdaSafeProp $r 'CatalogKey') RecordId=$(Get-LdaSafeProp $r 'EventRecordID') Rollback=$(Get-LdaSafeProp $r 'RollbackStatus')")
    }
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('=== Ошибки ===')
    foreach ($r in ($list | Where-Object { (Get-LdaSafeProp $_ 'GenerationStatus') -in @('FAILED', 'TIMEOUT') })) {
        [void]$sb.AppendLine("  $(Get-LdaSafeProp $r 'CatalogKey') [$(Get-LdaSafeProp $r 'GenerationStatus')] $(Get-LdaSafeProp $r 'Error')")
    }
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('=== Пропущенные ===')
    foreach ($r in ($list | Where-Object { (Get-LdaSafeProp $_ 'GenerationStatus') -in @('SKIPPED', 'MANUAL_REQUIRED') })) {
        [void]$sb.AppendLine("  $(Get-LdaSafeProp $r 'CatalogKey') $(Get-LdaSafeProp $r 'Message')")
    }
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('=== Откат ===')
    foreach ($r in $list) {
        $rb = Get-LdaSafeProp $r 'RollbackStatus'
        if ($rb -and $rb -ne 'NOT_REQUIRED') {
            [void]$sb.AppendLine("  $(Get-LdaSafeProp $r 'CatalogKey') => $rb")
        }
    }
    [System.IO.File]::WriteAllText($txtPath, $sb.ToString(), [System.Text.UTF8Encoding]::new($false))

    Write-LdaLog -Level INFO -Message "Отчёты сохранены: $OutputDir"
    return $OutputDir
}

function Get-LdaReportHistory {
    $base = Join-Path (Get-LdaRoot) 'Reports'
    if (-not (Test-Path $base)) { return @() }
    Get-ChildItem $base -Directory | Sort-Object Name -Descending | ForEach-Object {
        $json = Join-Path $_.FullName 'report.json'
        $summary = $null
        if (Test-Path $json) {
            try { $summary = (Get-Content $json -Raw -Encoding UTF8 | ConvertFrom-Json).Summary } catch { }
        }
        [pscustomobject]@{
            Name    = $_.Name
            Path    = $_.FullName
            HasJson = (Test-Path (Join-Path $_.FullName 'report.json'))
            HasCsv  = (Test-Path (Join-Path $_.FullName 'report.csv'))
            HasTxt  = (Test-Path (Join-Path $_.FullName 'report.txt'))
            Summary = $summary
        }
    }
}

Export-ModuleMember -Function @('Export-LdaReport', 'Get-LdaReportHistory', 'Get-LdaSafeProp')
