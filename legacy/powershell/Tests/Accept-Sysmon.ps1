#Requires -Version 5.1
<#
.SYNOPSIS
  Acceptance: Sysmon 1/7/11 must GENERATED when Sysmon is installed (admin).
#>
$ErrorActionPreference = 'Stop'
$Root = Split-Path $PSScriptRoot -Parent
$result = Join-Path $env:TEMP 'lda_accept_sysmon.json'

$script = @"
`$ErrorActionPreference = 'Continue'
`$Root = '$Root'
`$out = '$result'
Remove-Item `$out -Force -ErrorAction SilentlyContinue
Set-Location `$Root
foreach (`$m in @('Core','EventCatalog','EventVerifier','AuditManager','RollbackManager','ADManager','SystemManager','EventGenerator','ExecutionManager','ReportManager')) {
    Import-Module (Join-Path `$Root "Modules\`$m.psm1") -Force
}
Initialize-LdaEnvironment -RootPath `$Root | Out-Null
`$null = Import-LdaGenerators
if (-not (Test-LdaSysmonPresent)) {
    [pscustomobject]@{ Ok = `$false; Error = 'Sysmon not present'; Skipped = `$true } | ConvertTo-Json | Set-Content `$out -Encoding UTF8
    exit 0
}
`$s = Get-LdaSettings -Reload
`$s.execution.maxParallel = 1
`$s.verifier.timeoutSeconds = 12
Save-LdaSettings -Settings `$s
`$cat = Get-LdaEventCatalog -Reload
`$null = Update-LdaCatalogAvailability
`$events = @(`$cat | Where-Object { `$_.EventId -in 1,7,11 -and `$_.Channel -like '*Sysmon*' } | Sort-Object EventId)
`$batch = Start-LdaBatchExecution -Events `$events
`$ok = (`$batch.Generated -eq 3 -and `$batch.Failed -eq 0)
[pscustomobject]@{
    Ok = `$ok
    Generated = `$batch.Generated
    Failed = `$batch.Failed
    Results = @(`$batch.Results | ForEach-Object {
        [pscustomobject]@{ EventId = `$_.EventId; GenerationStatus = `$_.GenerationStatus; EventRecordID = `$_.EventRecordID }
    })
} | ConvertTo-Json -Depth 5 | Set-Content `$out -Encoding UTF8
if (`$ok) { exit 0 } else { exit 2 }
"@

$tmp = Join-Path $env:TEMP 'lda_accept_sysmon_run.ps1'
Set-Content -Path $tmp -Value $script -Encoding UTF8
$p = Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" `
    -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $tmp) `
    -Verb RunAs -Wait -PassThru
if (-not (Test-Path $result)) {
    Write-Host 'ACCEPT SYSMON FAIL: no result (UAC?)'
    exit 1
}
Get-Content $result -Raw
$j = Get-Content $result -Raw | ConvertFrom-Json
if ($j.Skipped) { Write-Host 'ACCEPT SYSMON SKIP (no Sysmon)'; exit 0 }
if ($j.Ok) { Write-Host 'ACCEPT SYSMON PASS'; exit 0 }
Write-Host 'ACCEPT SYSMON FAIL'
exit 2
