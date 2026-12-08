$ErrorActionPreference = 'Continue'
$log = Join-Path $env:TEMP 'lda_sysmon_diag.txt'
Remove-Item $log -Force -ErrorAction SilentlyContinue
function W([string]$m) { Add-Content -Path $log -Value $m; Write-Host $m }

$Root = Split-Path $PSScriptRoot -Parent
Set-Location $Root
foreach ($m in @('Core', 'EventCatalog', 'EventVerifier', 'AuditManager', 'RollbackManager', 'ADManager', 'SystemManager', 'EventGenerator', 'ExecutionManager', 'ReportManager')) {
    Import-Module (Join-Path $Root "Modules\$m.psm1") -Force
}
Initialize-LdaEnvironment -RootPath $Root | Out-Null
$null = Import-LdaGenerators

$s = Get-LdaSettings -Reload
$s.execution.maxParallel = 1
$s.execution.parallelEnabled = $false
$s.verifier.timeoutSeconds = 12
$s.verifier.maxEventsToScan = 200
Save-LdaSettings -Settings $s

W "Admin=$(Test-LdaAdmin) Sysmon=$(Test-LdaSysmonPresent)"
$cat = Get-LdaEventCatalog -Reload
$null = Update-LdaCatalogAvailability
$sys = @($cat | Where-Object { $_.Channel -like '*Sysmon*' })
W "Sysmon total=$($sys.Count) SUPPORTED=$((@($sys | Where-Object SupportStatus -eq 'SUPPORTED')).Count) MANUAL=$((@($sys | Where-Object SupportStatus -eq 'MANUAL')).Count)"

$ids = @(1, 3, 5, 7, 11, 12, 13, 17, 18, 22, 23)
$events = @($sys | Where-Object { $_.EventId -in $ids } | Sort-Object EventId)
W ("batch=" + (($events | ForEach-Object { $_.EventId }) -join ','))

$sw = [Diagnostics.Stopwatch]::StartNew()
$batch = Start-LdaBatchExecution -Events $events
$sw.Stop()
W ("elapsed=$([math]::Round($sw.Elapsed.TotalSeconds,1)) generated=$($batch.Generated) failed=$($batch.Failed) skipped=$($batch.Skipped)")
foreach ($r in @($batch.Results)) {
    W ("R id=$($r.EventId) status=$($r.GenerationStatus) rid=$($r.EventRecordID) msg=$($r.Message)")
}

$demo = @($cat | Where-Object { $_.EventId -in 4688, 4720 -and $_.SupportStatus -eq 'SUPPORTED' } | Select-Object -First 2)
$b2 = Start-LdaBatchExecution -Events $demo
W ("demo generated=$($b2.Generated) failed=$($b2.Failed)")
foreach ($r in @($b2.Results)) {
    W ("D id=$($r.EventId) status=$($r.GenerationStatus) rid=$($r.EventRecordID)")
}
W 'DONE'
