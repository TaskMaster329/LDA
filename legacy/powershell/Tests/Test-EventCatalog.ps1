$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Import-Module (Join-Path $Root 'Modules\Core.psm1') -Force
Import-Module (Join-Path $Root 'Modules\EventCatalog.psm1') -Force
Initialize-LdaEnvironment -RootPath $Root | Out-Null

$cat = Get-LdaEventCatalog -Reload
if ($cat.Count -lt 90) { throw "Expected expanded catalog (>=90), got $($cat.Count)" }
$dupKey = $cat | Group-Object CatalogKey | Where-Object Count -gt 1
if ($dupKey) { throw "Duplicate CatalogKey: $($dupKey.Name -join ',')" }
$e = Get-LdaEvent -CatalogKey 'Microsoft-Windows-Security-Auditing:4720'
if (-not $e) { throw '4720 missing' }
$sys = @($cat | Where-Object { $_.Channel -like '*Sysmon*' })
$app = @($cat | Where-Object { $_.Channel -eq 'Application' })
if ($sys.Count -lt 10) { throw "Expected expanded Sysmon catalog, got $($sys.Count)" }
if ($app.Count -lt 10) { throw "Expected expanded Application catalog, got $($app.Count)" }
$s = Search-LdaEvent -SupportStatus 'SUPPORTED'
if ($s.Count -lt 1) { throw 'No SUPPORTED events' }
Write-Host "Test-EventCatalog OK ($($cat.Count) events, Sysmon=$($sys.Count), Application=$($app.Count), SUPPORTED=$($s.Count))"
