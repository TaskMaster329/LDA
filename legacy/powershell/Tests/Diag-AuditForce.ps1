$ErrorActionPreference = 'Continue'
$log = Join-Path $env:TEMP 'lda_audit_force.txt'
Remove-Item $log -Force -ErrorAction SilentlyContinue
function W([string]$m) { Add-Content -Path $log -Value $m }

$sec = Get-WinEvent -ListLog Security
W ("Security IsEnabled=$($sec.IsEnabled) Records=$($sec.RecordCount) MaxSize=$($sec.MaximumSizeInBytes) Mode=$($sec.LogMode) IsLogFull=$(if ($sec.PSObject.Properties['IsLogFull']) { $sec.IsLogFull } else { 'n/a' })")

$lsa = 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa'
$sceBefore = $null
try { $sceBefore = (Get-ItemProperty $lsa -Name SCENoApplyLegacyAuditPolicy).SCENoApplyLegacyAuditPolicy } catch {}
W "SCE before=$sceBefore"

# Force legacy path temporarily
Set-ItemProperty -Path $lsa -Name SCENoApplyLegacyAuditPolicy -Type DWord -Value 0 -Force
W 'SCE set to 0'

$cat = '{6997984C-797A-11D9-BED3-505054503030}'
$sub = '{0CCE922B-69AE-11D9-BED3-505054503030}'
$uam = '{0CCE9235-69AE-11D9-BED3-505054503030}'
$acct = '{6997984E-797A-11D9-BED3-505054503030}'

foreach ($a in @(
        @('/set', "/category:$cat", '/success:enable'),
        @('/set', "/subcategory:$sub", '/success:enable'),
        @('/set', "/category:$acct", '/success:enable'),
        @('/set', "/subcategory:$uam", '/success:enable')
    )) {
    $p = Start-Process auditpol.exe -ArgumentList $a -Wait -PassThru -NoNewWindow -RedirectStandardOutput "$env:TEMP\aps.txt" -RedirectStandardError "$env:TEMP\apse.txt"
    W ("$($a -join ' ') => $($p.ExitCode)")
}

# Restart Audit service? can't easily. Try forcing LSA refresh via auditpol get
$null = Start-Process auditpol.exe -ArgumentList @('/get', "/subcategory:$sub") -Wait -PassThru -NoNewWindow -RedirectStandardOutput "$env:TEMP\apg.txt" -RedirectStandardError "$env:TEMP\apge.txt"
W ("get: $((Get-Content "$env:TEMP\apg.txt" -Raw) -replace '\r?\n',' | ')")

$before = 0
try { $before = [long](Get-WinEvent -FilterHashtable @{LogName='Security';Id=4688} -MaxEvents 1).RecordId } catch {}
W "before=$before now=$(Get-Date)"

# Multiple process spawn methods
cmd.exe /c "echo force_test"
Start-Process -FilePath "$env:SystemRoot\System32\notepad.exe" -PassThru | ForEach-Object { Start-Sleep -Milliseconds 500; Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
Start-Sleep -Seconds 3

$after = @(Get-WinEvent -FilterHashtable @{LogName='Security';Id=4688} -MaxEvents 5 -EA SilentlyContinue)
foreach ($e in $after) { W "4688 rid=$($e.RecordId) t=$($e.TimeCreated) new=$([long]$e.RecordId -gt $before)" }

$newest = @(Get-WinEvent -LogName Security -MaxEvents 8)
foreach ($e in $newest) { W "sec rid=$($e.RecordId) id=$($e.Id) t=$($e.TimeCreated)" }

# restore SCE
if ($null -ne $sceBefore) {
    Set-ItemProperty -Path $lsa -Name SCENoApplyLegacyAuditPolicy -Type DWord -Value $sceBefore -Force
}
else {
    Set-ItemProperty -Path $lsa -Name SCENoApplyLegacyAuditPolicy -Type DWord -Value 1 -Force
}
W "SCE restored"
