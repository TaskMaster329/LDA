#Requires -Version 5.1
<#
.SYNOPSIS
  Acceptance: safe demo 4688/4720 must GENERATED under admin.
#>
$ErrorActionPreference = 'Stop'
$Root = Split-Path $PSScriptRoot -Parent
$result = Join-Path $env:TEMP 'lda_accept_demo.json'
Remove-Item $result -Force -ErrorAction SilentlyContinue

$psi = Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" `
    -ArgumentList @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA',
        '-File', (Join-Path $Root 'Lda.ps1'),
        '-AutoDemo', '-NoRecoveryPrompt',
        '-ResultFile', $result
    ) `
    -Verb RunAs -Wait -PassThru

Write-Host "process_exit=$($psi.ExitCode)"
if (-not (Test-Path $result)) {
    Write-Host 'FAIL: no result file'
    exit 1
}
$j = Get-Content $result -Raw -Encoding UTF8 | ConvertFrom-Json
$j | ConvertTo-Json -Depth 6 | Write-Host
if ($j.Ok -and $j.Generated -eq 2) {
    Write-Host 'ACCEPT PASS'
    exit 0
}
Write-Host 'ACCEPT FAIL'
exit 2
