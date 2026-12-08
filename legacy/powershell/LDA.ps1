#Requires -Version 5.1
<#
.SYNOPSIS
  LDA — Windows Event Generation & Validation Framework
#>
[CmdletBinding()]
param(
    [switch]$NoElevate,
    [switch]$NoRecoveryPrompt,
    [switch]$AutoDemo,
    [string]$ResultFile,
    [switch]$ExportTask,
    [string[]]$CatalogKeys,
    [string]$OutputPath,
    [string]$TaskName,
    [switch]$IncludeParallel,
    [switch]$ConfirmIrreversible,
    [switch]$DomainConsent
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $Root

function Test-IsAdmin {
    $p = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-LdaLaunchArgs {
    $arg = @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA',
        '-File', $PSCommandPath
    )
    if ($NoElevate) { $arg += '-NoElevate' }
    if ($NoRecoveryPrompt) { $arg += '-NoRecoveryPrompt' }
    if ($AutoDemo) { $arg += '-AutoDemo' }
    if ($ResultFile) { $arg += @('-ResultFile', $ResultFile) }
    return $arg
}

# Ensure STA for WPF (and consistent host)
if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    $exe = Join-Path $PSHOME 'powershell.exe'
    if (Test-Path (Join-Path $PSHOME 'pwsh.exe')) { $exe = Join-Path $PSHOME 'pwsh.exe' }
    $p = Start-Process -FilePath $exe -ArgumentList (Get-LdaLaunchArgs) -Wait -PassThru
    exit $p.ExitCode
}

if (-not $AutoDemo) {
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml
}

if (-not $NoElevate -and -not (Test-IsAdmin)) {
    $exe = (Get-Process -Id $PID).Path
    if ($AutoDemo -and -not $ResultFile) {
        $logs = Join-Path $Root 'Logs'
        if (-not (Test-Path $logs)) { New-Item -ItemType Directory -Path $logs -Force | Out-Null }
        $ResultFile = Join-Path $logs ("autodemo-{0}.json" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
    }
    $p = Start-Process -FilePath $exe -Verb RunAs -ArgumentList (Get-LdaLaunchArgs) -Wait -PassThru
    if ($AutoDemo -and $ResultFile -and (Test-Path $ResultFile)) {
        try {
            $j = Get-Content $ResultFile -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($j.Ok) { exit 0 } else { exit 2 }
        }
        catch { exit 1 }
    }
    if ($null -ne $p) { exit $p.ExitCode }
    exit 1
}

$modules = @(
    'Core', 'EventCatalog', 'EventVerifier', 'AuditManager', 'RollbackManager',
    'ADManager', 'SystemManager', 'EventGenerator', 'ExecutionManager', 'ReportManager', 'UpdateManager',
    'TaskPackager'
)
foreach ($m in $modules) {
    $path = Join-Path $Root "Modules\$m.psm1"
    if (Test-Path $path) {
        Import-Module $path -Force -Global
    }
    else {
        Write-Warning "Модуль не найден: $path"
    }
}

Initialize-LdaEnvironment -RootPath $Root | Out-Null
$null = Import-LdaGenerators

if ($ExportTask) {
    if (-not $CatalogKeys -or @($CatalogKeys).Count -eq 0) {
        Write-Error 'Укажите -CatalogKeys для экспорта задачи (например Provider:EventId).'
        exit 1
    }
    if (-not $OutputPath) {
        $outDir = Join-Path $Root 'Exports'
        if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir -Force | Out-Null }
        $OutputPath = Join-Path $outDir ("LDA-Task-{0}.ps1" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
    }
    $exported = Export-LdaTaskScript -CatalogKeys $CatalogKeys -OutputPath $OutputPath -TaskName $TaskName `
        -IncludeParallel:$IncludeParallel -ConfirmIrreversible:$ConfirmIrreversible -DomainConsent:$DomainConsent
    Write-Host ("Экспорт задачи LDA: {0} ({1} событий, {2:N0} байт)" -f $exported.OutputPath, $exported.EventCount, $exported.SizeBytes) -ForegroundColor Green
    exit 0
}

if ($AutoDemo) {
    if (-not (Test-IsAdmin)) {
        Write-Error 'AutoDemo требует права администратора.'
        exit 1
    }
    if (-not $ResultFile) {
        $logs = Join-Path (Get-LdaRoot) 'Logs'
        if (-not (Test-Path $logs)) { New-Item -ItemType Directory -Path $logs -Force | Out-Null }
        $ResultFile = Join-Path $logs ("autodemo-{0}.json" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
    }

    $sw = [Diagnostics.Stopwatch]::StartNew()
    $cat = @(Get-LdaEventCatalog)
    $events = @(
        $cat | Where-Object { $_.EventId -in 4688, 4720 -and $_.SupportStatus -eq 'SUPPORTED' } |
            Sort-Object EventId |
            Select-Object -First 2
    )
    if (@($events).Count -lt 2) {
        $payload = [ordered]@{
            Ok        = $false
            Error     = 'Safe demo events 4688/4720 not found in catalog'
            ElapsedSec = 0
        }
        [System.IO.File]::WriteAllText($ResultFile, ($payload | ConvertTo-Json -Depth 6), [System.Text.UTF8Encoding]::new($false))
        Write-Host "FAIL: catalog missing demo events"
        exit 2
    }

    Write-Host "AutoDemo: $($events.CatalogKey -join ', ')"
    $batch = Start-LdaBatchExecution -Events $events -ConfirmIrreversible:$false -DomainConsent:$false
    $sw.Stop()

    $rows = @()
    foreach ($r in @($batch.Results)) {
        $rows += [ordered]@{
            CatalogKey       = $r.CatalogKey
            EventId          = $r.EventId
            GenerationStatus = $r.GenerationStatus
            RollbackStatus   = $r.RollbackStatus
            EventRecordID    = $r.EventRecordID
            Message          = $r.Message
        }
        Write-Host ("  {0} => {1} rid={2}" -f $r.CatalogKey, $r.GenerationStatus, $r.EventRecordID)
    }

    $ok = (@($batch.Results).Count -eq 2) -and (@($batch.Results | Where-Object { $_.GenerationStatus -eq 'GENERATED' }).Count -eq 2)
    $payload = [ordered]@{
        Ok             = [bool]$ok
        ElapsedSec     = [math]::Round($sw.Elapsed.TotalSeconds, 1)
        Generated      = $batch.Generated
        Failed         = $batch.Failed
        Skipped        = $batch.Skipped
        ReportDirectory = $batch.ReportDirectory
        Results        = $rows
        FinishedAt     = (Get-Date).ToString('o')
    }
    [System.IO.File]::WriteAllText($ResultFile, ($payload | ConvertTo-Json -Depth 8), [System.Text.UTF8Encoding]::new($false))
    Write-Host ("AutoDemo done Ok={0} in {1}s -> {2}" -f $ok, $payload.ElapsedSec, $ResultFile)
    if ($ok) { exit 0 } else { exit 2 }
}

if (-not $NoRecoveryPrompt) {
    $incomplete = @(Test-LdaIncompleteExecutions)
    # Ignore stale incomplete states older than 2 hours — mark them abandoned
    $fresh = @()
    foreach ($item in $incomplete) {
        $stateFile = Join-Path $item.Path 'state.json'
        $ageHours = 99
        if (Test-Path $stateFile) {
            $ageHours = ((Get-Date) - (Get-Item $stateFile).LastWriteTime).TotalHours
        }
        if ($ageHours -gt 2) {
            try {
                $st = Get-Content $stateFile -Raw -Encoding UTF8 | ConvertFrom-Json
                $st.NeedsRecovery = $false
                $st.Status = 'ABANDONED'
                [System.IO.File]::WriteAllText($stateFile, ($st | ConvertTo-Json -Depth 10), [System.Text.UTF8Encoding]::new($false))
            }
            catch { }
        }
        else {
            $fresh += $item
        }
    }
    if ($fresh.Count -gt 0 -and $fresh.Count -le 10) {
        $list = ($fresh | ForEach-Object { "$($_.ExecutionId) [$($_.Status)] $($_.CatalogKey)" }) -join "`n"
        $r = [System.Windows.MessageBox]::Show(
            "Найдены незавершённые операции ($($fresh.Count)):`n`n$list`n`nВыполнить восстановление?",
            'LDA — Recovery',
            [System.Windows.MessageBoxButton]::YesNo,
            [System.Windows.MessageBoxImage]::Warning
        )
        if ($r -eq [System.Windows.MessageBoxResult]::Yes) {
            foreach ($item in $fresh) {
                Invoke-LdaRecovery -ExecutionId $item.ExecutionId | Out-Null
            }
        }
    }
    elseif ($fresh.Count -gt 10) {
        [System.Windows.MessageBox]::Show(
            "Найдено $($fresh.Count) незавершённых операций. Авто-recovery пропущен (слишком много). Откройте State\executions при необходимости.",
            'LDA — Recovery',
            [System.Windows.MessageBoxButton]::OK,
            [System.Windows.MessageBoxImage]::Information
        ) | Out-Null
    }
}

. (Join-Path $Root 'GUI\MainWindow.ps1')
