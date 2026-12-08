#Requires -Version 5.1
Set-StrictMode -Version Latest

function Get-LdaGeneratorScriptMap {
    <#
    .SYNOPSIS
      Map CatalogKey -> generator .ps1 path by scanning Register-LdaGenerator calls.
    #>
    $dir = Join-Path (Get-LdaRoot) 'Modules\Generators'
    $map = @{}
    if (-not (Test-Path -LiteralPath $dir)) { return $map }
    Get-ChildItem -LiteralPath $dir -Filter '*.ps1' -File |
        Where-Object { $_.Name -ne '_Init.ps1' } |
        ForEach-Object {
            $path = $_.FullName
            $text = Get-Content -LiteralPath $path -Raw -ErrorAction SilentlyContinue
            if (-not $text) { return }
            $matches = [regex]::Matches($text, "Register-LdaGenerator\s+-CatalogKey\s+'([^']+)'")
            foreach ($m in $matches) {
                $map[$m.Groups[1].Value] = $path
            }
            $matches2 = [regex]::Matches($text, 'Register-LdaGenerator\s+-CatalogKey\s+"([^"]+)"')
            foreach ($m in $matches2) {
                $map[$m.Groups[1].Value] = $path
            }
        }
    return $map
}

function Resolve-LdaTaskEvents {
    [CmdletBinding()]
    param(
        [string[]]$CatalogKeys,
        [object[]]$Events
    )
    $all = @(Get-LdaEventCatalog)
    $byKey = @{}
    foreach ($e in $all) { $byKey[[string]$e.CatalogKey] = $e }

    $selected = [System.Collections.Generic.List[object]]::new()
    if ($Events) {
        foreach ($e in @($Events)) {
            if ($e.CatalogKey) { [void]$selected.Add($e) }
        }
    }
    if ($CatalogKeys) {
        foreach ($k in @($CatalogKeys)) {
            if ($byKey.ContainsKey([string]$k)) {
                [void]$selected.Add($byKey[[string]$k])
            }
            else {
                Write-LdaLog -Level WARN -Message "Task pack: unknown CatalogKey '$k'" -Category 'TaskPackager'
            }
        }
    }

    # Distinct by CatalogKey
    $seen = @{}
    $out = @()
    foreach ($e in $selected) {
        $k = [string]$e.CatalogKey
        if ($seen.ContainsKey($k)) { continue }
        $seen[$k] = $true
        $out += $e
    }
    return $out
}

function Export-LdaTaskScript {
    <#
    .SYNOPSIS
      Builds a single self-contained PowerShell script for the client with selected events.
      Rollback remains enabled (same ExecutionManager/RollbackManager pipeline).
    #>
    [CmdletBinding()]
    param(
        [string[]]$CatalogKeys,
        [object[]]$Events,
        [Parameter(Mandatory)][string]$OutputPath,
        [string]$TaskName,
        [switch]$IncludeParallel,
        [switch]$ConfirmIrreversible,
        [switch]$DomainConsent,
        [switch]$KeepWorkDir
    )

    $selected = @(Resolve-LdaTaskEvents -CatalogKeys $CatalogKeys -Events $Events)
    if (@($selected).Count -eq 0) {
        throw 'Не выбрано ни одного события для задачи LDA.'
    }

    $root = Get-LdaRoot
    $version = Get-LdaVersion
    if (-not $TaskName) {
        $TaskName = 'LDA-Task-{0}' -f (Get-Date -Format 'yyyyMMdd-HHmmss')
    }

    $stage = Join-Path $env:TEMP ("lda_task_pack_{0}" -f [guid]::NewGuid().ToString('N'))
    $payload = Join-Path $stage 'LDA'
    New-Item -ItemType Directory -Path $payload -Force | Out-Null

    try {
        # Runtime modules (no GUI / UpdateManager / TaskPackager)
        $modules = @(
            'Core', 'EventCatalog', 'EventVerifier', 'AuditManager', 'RollbackManager',
            'ADManager', 'SystemManager', 'EventGenerator', 'ExecutionManager', 'ReportManager'
        )
        $modDir = Join-Path $payload 'Modules'
        New-Item -ItemType Directory -Path $modDir -Force | Out-Null
        foreach ($m in $modules) {
            $src = Join-Path $root "Modules\$m.psm1"
            if (-not (Test-Path -LiteralPath $src)) { throw "Missing module: $m" }
            Copy-Item -LiteralPath $src -Destination (Join-Path $modDir "$m.psm1") -Force
        }

        # Generators: only scripts that register selected keys (+ _Init)
        $genDir = Join-Path $modDir 'Generators'
        New-Item -ItemType Directory -Path $genDir -Force | Out-Null
        $init = Join-Path $root 'Modules\Generators\_Init.ps1'
        if (Test-Path -LiteralPath $init) {
            Copy-Item -LiteralPath $init -Destination (Join-Path $genDir '_Init.ps1') -Force
        }
        $map = Get-LdaGeneratorScriptMap
        $genFiles = @{}
        $missingGen = @()
        foreach ($e in $selected) {
            $k = [string]$e.CatalogKey
            if ($map.ContainsKey($k)) {
                $genFiles[$map[$k]] = $true
            }
            else {
                $missingGen += $k
            }
        }
        if (@($missingGen).Count -gt 0) {
            Write-LdaLog -Level WARN -Message ("No generator script for: " + ($missingGen -join ', ')) -Category 'TaskPackager'
        }
        foreach ($gf in $genFiles.Keys) {
            Copy-Item -LiteralPath $gf -Destination (Join-Path $genDir (Split-Path $gf -Leaf)) -Force
        }

        # Config: filtered events + client settings
        $cfgDir = Join-Path $payload 'Config'
        New-Item -ItemType Directory -Path $cfgDir -Force | Out-Null

        $settings = Get-LdaSettings
        $clientSettings = [ordered]@{
            version         = $version
            displayName     = 'LDA'
            displayNameRu   = 'LDA'
            generationMode  = $settings.generationMode
            theme           = 'Dark'
            language        = 'ru'
            verifier        = $settings.verifier
            rollback        = $settings.rollback
            logging         = $settings.logging
            domain          = $settings.domain
            testObjects     = $settings.testObjects
            reports         = @{ outputDir = 'Reports'; formats = @('json', 'csv', 'txt') }
            updates         = @{ updateUrl = ''; checkOnStartup = $false; autoInstall = $false }
            execution       = @{
                stopOnError          = $false
                delayBetweenEventsMs = 400
                confirmIrreversible  = [bool]$ConfirmIrreversible
                confirmReboot        = [bool]$ConfirmIrreversible
                maxParallel          = $(if ($IncludeParallel) { 3 } else { 1 })
                parallelEnabled      = [bool]$IncludeParallel
            }
            task            = @{
                name       = $TaskName
                createdAt  = (Get-Date).ToString('o')
                eventCount = @($selected).Count
                catalogKeys = @($selected | ForEach-Object { $_.CatalogKey })
            }
        }
        if ($clientSettings.testObjects -and $clientSettings.testObjects.PSObject.Properties['namePrefix']) {
            # ensure LDA_ prefix
        }
        $settingsPath = Join-Path $cfgDir 'settings.json'
        [System.IO.File]::WriteAllText(
            $settingsPath,
            ($clientSettings | ConvertTo-Json -Depth 10),
            [System.Text.UTF8Encoding]::new($false)
        )

        # Filtered catalog JSON (array of raw event objects from config files preferred)
        $rawEvents = @()
        foreach ($cfgName in @('events.json', 'events-extra.json')) {
            $p = Join-Path $root "Config\$cfgName"
            if (Test-Path -LiteralPath $p) {
                $j = Get-Content -LiteralPath $p -Raw -Encoding UTF8 | ConvertFrom-Json
                if ($j -is [System.Array]) { $rawEvents += @($j) }
                elseif ($j.events) { $rawEvents += @($j.events) }
                else { $rawEvents += @($j) }
            }
        }
        $keySet = @{}
        foreach ($e in $selected) { $keySet[[string]$e.CatalogKey] = $true }
        $filtered = @($rawEvents | Where-Object {
                $ck = $null
                if ($_.PSObject.Properties['catalogKey']) { $ck = [string]$_.catalogKey }
                elseif ($_.PSObject.Properties['CatalogKey']) { $ck = [string]$_.CatalogKey }
                elseif ($_.provider -and $_.eventId) { $ck = "$($_.provider):$($_.eventId)" }
                $ck -and $keySet.ContainsKey($ck)
            })
        if (@($filtered).Count -eq 0) {
            # Fallback: serialize selected catalog objects
            $filtered = @($selected | ForEach-Object {
                    [ordered]@{
                        catalogKey           = $_.CatalogKey
                        eventId              = $_.EventId
                        provider             = $_.Provider
                        channel              = $_.Channel
                        category             = $_.Category
                        nameRu               = $_.NameRu
                        supportStatus        = $_.SupportStatus
                        generationMethod     = $_.GenerationMethod
                        auditPolicy          = @($_.AuditPolicy)
                        rollback             = $_.Rollback
                        requiresConfirmation = [bool]$_.RequiresConfirmation
                        limitations          = $_.Limitations
                        plannedActions       = $_.PlannedActions
                    }
                })
        }
        $eventsDoc = [ordered]@{
            schemaVersion = '1.0'
            updated       = (Get-Date).ToString('o')
            source        = "LDA task pack $TaskName"
            count         = @($filtered).Count
            events        = @($filtered)
        }
        [System.IO.File]::WriteAllText(
            (Join-Path $cfgDir 'events.json'),
            (ConvertTo-Json -InputObject $eventsDoc -Depth 12),
            [System.Text.UTF8Encoding]::new($false)
        )

        # Categories optional
        $catSrc = Join-Path $root 'Config\categories.json'
        if (Test-Path -LiteralPath $catSrc) {
            Copy-Item -LiteralPath $catSrc -Destination (Join-Path $cfgDir 'categories.json') -Force
        }

        # VERSION + marker
        Set-Content -Path (Join-Path $payload 'VERSION') -Value $version -Encoding ASCII
        foreach ($d in @('Logs', 'Reports', 'State\executions', 'Data', 'Assets')) {
            New-Item -ItemType Directory -Path (Join-Path $payload $d) -Force | Out-Null
        }

        # Manifest for client runner
        $manifest = [ordered]@{
            Product     = 'LDA'
            Version     = $version
            TaskName    = $TaskName
            CreatedAt   = (Get-Date).ToString('o')
            EventCount  = @($selected).Count
            CatalogKeys = @($selected | ForEach-Object { $_.CatalogKey })
            Rollback    = $true
            Parallel    = [bool]$IncludeParallel
        }
        [System.IO.File]::WriteAllText(
            (Join-Path $payload 'task-manifest.json'),
            ($manifest | ConvertTo-Json -Depth 6),
            [System.Text.UTF8Encoding]::new($false)
        )

        # Zip payload
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zipPath = Join-Path $stage 'payload.zip'
        if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
        [System.IO.Compression.ZipFile]::CreateFromDirectory($payload, $zipPath, [System.IO.Compression.CompressionLevel]::Optimal, $false)
        $b64 = [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($zipPath))

        $keysComment = ($selected | ForEach-Object {
                $label = if ($_.NameRu) { [string]$_.NameRu } else { [string]$_.Name }
                "  - $($_.CatalogKey) ($label)"
            }) -join "`r`n"
        $outDir = Split-Path -Parent $OutputPath
        if ($outDir -and -not (Test-Path -LiteralPath $outDir)) {
            New-Item -ItemType Directory -Path $outDir -Force | Out-Null
        }

        $keepFlag = if ($KeepWorkDir) { '$true' } else { '$false' }
        $confirmFlag = if ($ConfirmIrreversible) { '$true' } else { '$false' }
        $domainFlag = if ($DomainConsent) { '$true' } else { '$false' }

        $script = @"
#Requires -Version 5.1
<#
.SYNOPSIS
  LDA client task - self-contained event generation with rollback.

.DESCRIPTION
  Generated by LDA $version
  Task: $TaskName
  Events ($($selected.Count)):
$keysComment

  Run elevated. Temporary objects are rolled back after each event.
#>
[CmdletBinding()]
param(
    [switch]`$NoElevate,
    [switch]`$KeepWorkDir,
    [switch]`$SkipRollback,
    [string]`$ResultFile
)

`$ErrorActionPreference = 'Stop'
`$DefaultKeepWorkDir = $keepFlag
`$DefaultConfirm = $confirmFlag
`$DefaultDomain = $domainFlag
if (-not `$PSBoundParameters.ContainsKey('KeepWorkDir')) { `$KeepWorkDir = `$DefaultKeepWorkDir }

function Test-IsAdmin {
    `$p = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    return `$p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

if (-not `$NoElevate -and -not (Test-IsAdmin)) {
    `$exe = (Get-Process -Id `$PID).Path
    `$arg = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', `$PSCommandPath)
    if (`$KeepWorkDir) { `$arg += '-KeepWorkDir' }
    if (`$SkipRollback) { `$arg += '-SkipRollback' }
    if (`$ResultFile) { `$arg += @('-ResultFile', `$ResultFile) }
    `$p = Start-Process -FilePath `$exe -Verb RunAs -ArgumentList `$arg -Wait -PassThru
    exit `$(if (`$null -ne `$p) { `$p.ExitCode } else { 1 })
}

`$PayloadBase64 = @'
$b64
'@

`$workRoot = Join-Path `$env:TEMP ('LDA_Task_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path `$workRoot -Force | Out-Null
`$zipPath = Join-Path `$workRoot 'payload.zip'
[System.IO.File]::WriteAllBytes(`$zipPath, [Convert]::FromBase64String(`$PayloadBase64))
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::ExtractToDirectory(`$zipPath, `$workRoot)

`$Root = `$workRoot
Set-Location `$Root

`$modules = @(
    'Core', 'EventCatalog', 'EventVerifier', 'AuditManager', 'RollbackManager',
    'ADManager', 'SystemManager', 'EventGenerator', 'ExecutionManager', 'ReportManager'
)
foreach (`$m in `$modules) {
    Import-Module (Join-Path `$Root "Modules\`$m.psm1") -Force -Global
}

Initialize-LdaEnvironment -RootPath `$Root | Out-Null
`$null = Import-LdaGenerators

`$manifest = Get-Content (Join-Path `$Root 'task-manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json
`$keys = @(`$manifest.CatalogKeys)
`$catalog = @(Get-LdaEventCatalog)
`$events = @(`$catalog | Where-Object { `$keys -contains `$_.CatalogKey })
if (@(`$events).Count -eq 0) { throw 'В распакованной задаче нет событий каталога.' }

Write-Host ("LDA task: {0} | events: {1} | rollback: on" -f `$manifest.TaskName, @(`$events).Count) -ForegroundColor Cyan

`$settings = Get-LdaSettings
if (`$SkipRollback) {
    try { `$settings.rollback.enabled = `$false; Save-LdaSettings -Settings `$settings } catch { }
}

`$cancel = @{ CancelRequested = `$false }
`$batch = Start-LdaBatchExecution -Events `$events -Cancel `$cancel `
    -ConfirmIrreversible:`$DefaultConfirm -DomainConsent:`$DefaultDomain

`$summary = [ordered]@{
    Ok              = (`$batch.Failed -eq 0)
    Product         = 'LDA'
    TaskName        = `$manifest.TaskName
    BatchId         = `$batch.BatchId
    Generated       = `$batch.Generated
    Failed          = `$batch.Failed
    Skipped         = `$batch.Skipped
    RollbackFailed  = `$batch.RollbackFailed
    ReportDirectory = `$batch.ReportDirectory
    WorkDir         = `$Root
}
if (-not `$ResultFile) {
    `$ResultFile = Join-Path `$Root ('task-result-{0}.json' -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
}
[System.IO.File]::WriteAllText(`$ResultFile, (`$summary | ConvertTo-Json -Depth 6), [System.Text.UTF8Encoding]::new(`$false))
Write-Host ("Done. Generated={0} Failed={1} Skipped={2} Report={3}" -f `$batch.Generated, `$batch.Failed, `$batch.Skipped, `$batch.ReportDirectory)
Write-Host ("Result: `$ResultFile")

if (-not `$KeepWorkDir) {
    Set-Location `$env:TEMP
    try { Remove-Item -LiteralPath `$workRoot -Recurse -Force -ErrorAction SilentlyContinue } catch { }
}

if (`$summary.Ok) { exit 0 } else { exit 2 }
"@

        [System.IO.File]::WriteAllText($OutputPath, $script, [System.Text.UTF8Encoding]::new($true))
        Write-LdaLog -Level INFO -Message "Task script exported: $OutputPath ($($selected.Count) events)" -Category 'TaskPackager'

        return [pscustomobject]@{
            OutputPath  = $OutputPath
            TaskName    = $TaskName
            EventCount  = @($selected).Count
            CatalogKeys = @($selected | ForEach-Object { $_.CatalogKey })
            SizeBytes   = (Get-Item -LiteralPath $OutputPath).Length
            Version     = $version
        }
    }
    finally {
        if (Test-Path -LiteralPath $stage) {
            Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

Export-ModuleMember -Function @(
    'Get-LdaGeneratorScriptMap',
    'Resolve-LdaTaskEvents',
    'Export-LdaTaskScript'
)
