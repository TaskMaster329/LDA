$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
foreach ($m in @('Core','EventCatalog','EventVerifier','AuditManager','RollbackManager','ADManager','SystemManager','EventGenerator','ExecutionManager','ReportManager','UpdateManager')) {
    Import-Module (Join-Path $Root "Modules\$m.psm1") -Force
}
Initialize-LdaEnvironment -RootPath $Root | Out-Null
Import-LdaGenerators -Force | Out-Null
$cat = Get-LdaEventCatalog -Reload
$missing = @()
foreach ($e in $cat) {
    if (-not (Get-LdaGenerator -CatalogKey $e.CatalogKey)) { $missing += $e.CatalogKey }
}
if ($missing.Count) { throw "Missing generators: $($missing -join ', ')" }
Write-Host "Test-Generators OK ($($cat.Count)/$($cat.Count))"
