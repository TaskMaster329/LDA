$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Import-Module (Join-Path $Root 'Modules\Core.psm1') -Force
Import-Module (Join-Path $Root 'Modules\EventVerifier.psm1') -Force
Initialize-LdaEnvironment -RootPath $Root | Out-Null

# Confirm API returns structured object without throwing for a recent System log query window
$start = (Get-Date).AddDays(-1)
$r = Confirm-LdaEvent -EventId 6005 -Provider 'EventLog' -Channel 'System' -StartTime $start
if ($null -eq $r.Found) { throw 'Confirm result malformed' }
Write-Host "Test-EventVerifier OK (Found=$($r.Found))"
