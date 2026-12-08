$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Import-Module (Join-Path $Root 'Modules\Core.psm1') -Force
Initialize-LdaEnvironment -RootPath $Root | Out-Null

$id = New-LdaExecutionId
if ($id -notmatch '^LDA-\d{14}-') { throw "Bad execution id: $id" }
$os = Get-LdaOSInfo
if (-not $os.ComputerName) { throw 'OS info missing ComputerName' }
$v = Get-LdaVersion
if (-not $v) { throw 'VERSION empty' }
Write-Host "Test-Core OK ($v, $id)"
