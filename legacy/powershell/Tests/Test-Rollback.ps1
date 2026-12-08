$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Import-Module (Join-Path $Root 'Modules\Core.psm1') -Force
Import-Module (Join-Path $Root 'Modules\RollbackManager.psm1') -Force
Initialize-LdaEnvironment -RootPath $Root | Out-Null

$exec = New-LdaExecutionId
$null = New-LdaRollbackJournal -ExecutionId $exec
$dir = Join-Path (Get-LdaStatePath -ExecutionId $exec) 'files'
New-Item -ItemType Directory -Path $dir -Force | Out-Null
$file = Join-Path $dir 't.txt'
Set-Content $file 'x'
Register-LdaRollbackAction -ExecutionId $exec -Type File -Target $file -Marker $exec
$r = Invoke-LdaRollback -ExecutionId $exec
if ($r.Status -ne 'ROLLED_BACK') { throw "Rollback status $($r.Status)" }
if (Test-Path $file) { throw 'File not removed' }
Write-Host "Test-Rollback OK"
