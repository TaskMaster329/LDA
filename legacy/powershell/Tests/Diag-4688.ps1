$ErrorActionPreference = 'Continue'
$log = Join-Path $env:TEMP 'lda_diag2.txt'
Remove-Item $log -Force -ErrorAction SilentlyContinue
function W([string]$m) { Add-Content -Path $log -Value $m }

$Root = Split-Path $PSScriptRoot -Parent
Set-Location $Root
foreach ($m in @('Core', 'EventCatalog', 'EventVerifier', 'AuditManager', 'RollbackManager', 'ADManager', 'SystemManager', 'EventGenerator', 'ExecutionManager')) {
    Import-Module (Join-Path $Root "Modules\$m.psm1") -Force
}
Initialize-LdaEnvironment -RootPath $Root | Out-Null
Import-LdaGenerators | Out-Null

$e = Get-LdaEventCatalog | Where-Object { $_.EventId -eq 4688 } | Select-Object -First 1
$id = New-LdaExecutionId
New-LdaRollbackJournal -ExecutionId $id | Out-Null
$init = Initialize-LdaAuditForEvent -Event $e -ExecutionId $id
W ("audit enabled=$(($init.Enabled) -join ',')")

$cat = '{6997984C-797A-11D9-BED3-505054503030}'
$r = Invoke-LdaAuditPol -Arguments @('/set', "/category:$cat", '/success:enable')
W ("category set exit=$($r.ExitCode) $($r.Output -replace '\r?\n',' | ')")

$sub = '{0CCE922B-69AE-11D9-BED3-505054503030}'
$r2 = Invoke-LdaAuditPol -Arguments @('/get', "/subcategory:$sub")
W ("sub get: $($r2.Output -replace '\r?\n',' | ')")

$wm = Get-LdaEventWatermark -EventId 4688 -Channel Security
W ("watermark=$wm Get-Date=$(Get-Date)")

$p = Start-Process -FilePath cmd.exe -ArgumentList '/c echo diag & exit 0' -PassThru -WindowStyle Hidden -Wait
W ("pid=$($p.Id)")
Start-Sleep -Seconds 2

$raw = @(Get-WinEvent -FilterHashtable @{ LogName = 'Security'; Id = 4688 } -MaxEvents 3 -ErrorAction SilentlyContinue)
foreach ($ev in $raw) {
    W ("4688 rid=$($ev.RecordId) time=$($ev.TimeCreated) newer=$([long]$ev.RecordId -gt $wm)")
}

$confirm = Confirm-LdaEvent -EventId 4688 -Provider 'Microsoft-Windows-Security-Auditing' -Channel 'Security' -StartTime (Get-Date) -MinRecordId $wm
W ("confirm Found=$($confirm.Found) RID=$($confirm.EventRecordID)")

$sw = [Diagnostics.Stopwatch]::StartNew()
$res = Start-LdaEventExecution -Event $e
$sw.Stop()
W ("exec sec=$([math]::Round($sw.Elapsed.TotalSeconds,1)) gen=$($res.GenerationStatus) msg=$($res.Message) rid=$($res.EventRecordID)")

$e2 = Get-LdaEventCatalog | Where-Object { $_.EventId -eq 4720 } | Select-Object -First 1
$sw2 = [Diagnostics.Stopwatch]::StartNew()
$res2 = Start-LdaEventExecution -Event $e2
$sw2.Stop()
W ("exec4720 sec=$([math]::Round($sw2.Elapsed.TotalSeconds,1)) gen=$($res2.GenerationStatus) msg=$($res2.Message) rid=$($res2.EventRecordID)")
