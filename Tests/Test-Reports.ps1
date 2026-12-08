$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Import-Module (Join-Path $Root 'Modules\Core.psm1') -Force
Import-Module (Join-Path $Root 'Modules\ReportManager.psm1') -Force
Initialize-LdaEnvironment -RootPath $Root | Out-Null

$results = @(
    [pscustomobject]@{
        ExecutionId = 'LDA-TEST'
        CatalogKey = 'Microsoft-Windows-Security-Auditing:4688'
        EventId = 4688
        Provider = 'Microsoft-Windows-Security-Auditing'
        Channel = 'Security'
        GenerationMethod = 'Native'
        EventRecordID = 1
        GenerationStatus = 'GENERATED'
        RollbackStatus = 'NOT_REQUIRED'
        StartTime = (Get-Date).ToString('o')
        EndTime = (Get-Date).ToString('o')
        Hostname = $env:COMPUTERNAME
        Error = $null
        Message = 'ok'
    }
)
$dir = Export-LdaReport -Results $results -BatchId 'LDA-TEST-BATCH'
foreach ($f in 'report.json', 'report.csv', 'report.txt') {
    if (-not (Test-Path (Join-Path $dir $f))) { throw "Missing $f" }
}
Write-Host "Test-Reports OK ($dir)"
