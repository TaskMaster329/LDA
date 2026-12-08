#Requires -Version 5.1
Set-StrictMode -Version Latest

function Test-LdaSysmonPresent {
    if (Get-WinEvent -ListProvider 'Microsoft-Windows-Sysmon' -ErrorAction SilentlyContinue) { return $true }
    $svc = Get-Service -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'Sysmon*' }
    return [bool]$svc
}

function New-LdaTempService {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ExecutionId,
        [string]$BinPath,
        [switch]$InvalidBinPath
    )
    $short = ($ExecutionId -replace '[^a-zA-Z0-9]', '')
    if ($short.Length -gt 10) { $short = $short.Substring($short.Length - 10) }
    $name = "LdaSvc$short"
    if ($InvalidBinPath) {
        $BinPath = 'C:\Windows\System32\Lda_Nonexistent_' + $short + '.exe'
    }
    elseif (-not $BinPath) {
        $BinPath = 'C:\Windows\System32\cmd.exe /c exit 0'
    }
    $out = & sc.exe create $name binPath= $BinPath start= demand DisplayName= "Lda Temp $short" 2>&1
    if ($LASTEXITCODE -ne 0) { throw "sc create failed: $out" }
    Register-LdaRollbackAction -ExecutionId $ExecutionId -Type Service -Target $name -Marker $ExecutionId
    return $name
}

function Remove-LdaTempService {
    param([Parameter(Mandatory)][string]$Name)
    if ($Name -notlike 'Lda*') { throw "Запрещено удалять службу $Name" }
    & sc.exe stop $Name 2>$null | Out-Null
    Start-Sleep -Milliseconds 400
    & sc.exe delete $Name 2>$null | Out-Null
}

function New-LdaTempScheduledTask {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ExecutionId,
        [switch]$Disabled
    )
    $short = ($ExecutionId -replace '[^a-zA-Z0-9]', '')
    if ($short.Length -gt 10) { $short = $short.Substring($short.Length - 10) }
    $name = "Lda_Task_$short"
    $action = New-ScheduledTaskAction -Execute 'cmd.exe' -Argument "/c echo $ExecutionId"
    $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddYears(1)
    $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Limited
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    Register-ScheduledTask -TaskName $name -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force -ErrorAction Stop | Out-Null
    if ($Disabled) { Disable-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue | Out-Null }
    Register-LdaRollbackAction -ExecutionId $ExecutionId -Type ScheduledTask -Target $name -Marker $ExecutionId
    return $name
}

function New-LdaTempFirewallRule {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ExecutionId,
        [string]$DisplayName,
        [int]$LocalPort = 61999
    )
    if (-not $DisplayName) {
        $short = ($ExecutionId -replace '[^a-zA-Z0-9]', '')
        if ($short.Length -gt 10) { $short = $short.Substring($short.Length - 10) }
        $DisplayName = "Lda_FW_$short"
    }
    if ($DisplayName -notlike 'Lda*') { throw 'Имя правила должно начинаться с Lda' }
    New-NetFirewallRule -DisplayName $DisplayName -Direction Inbound -Action Allow -Protocol TCP -LocalPort $LocalPort -Profile Any -Enabled True -ErrorAction Stop | Out-Null
    Register-LdaRollbackAction -ExecutionId $ExecutionId -Type FirewallRule -Target $DisplayName -Marker $ExecutionId
    return $DisplayName
}

function New-LdaTempFile {
    param(
        [Parameter(Mandatory)][string]$ExecutionId,
        [string]$Content
    )
    $dir = Join-Path (Get-LdaStatePath -ExecutionId $ExecutionId) 'files'
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $path = Join-Path $dir "marker_$ExecutionId.txt"
    if (-not $Content) { $Content = "Lda marker $ExecutionId" }
    Set-Content -Path $path -Value $Content -Encoding UTF8
    Register-LdaRollbackAction -ExecutionId $ExecutionId -Type File -Target $path -Marker $ExecutionId
    return $path
}

function Set-LdaFileAudit {
    param(
        [Parameter(Mandatory)][string]$Path
    )
    $acl = Get-Acl -Path $Path
    $user = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
    $rule = New-Object System.Security.AccessControl.FileSystemAuditRule(
        $user,
        [System.Security.AccessControl.FileSystemRights]::ReadData,
        [System.Security.AccessControl.AuditFlags]::Success
    )
    $acl.AddAuditRule($rule) | Out-Null
    Set-Acl -Path $Path -AclObject $acl
}

Export-ModuleMember -Function @(
    'Test-LdaSysmonPresent',
    'New-LdaTempService',
    'Remove-LdaTempService',
    'New-LdaTempScheduledTask',
    'New-LdaTempFirewallRule',
    'New-LdaTempFile',
    'Set-LdaFileAudit'
)
