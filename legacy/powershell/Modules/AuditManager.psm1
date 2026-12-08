#Requires -Version 5.1
Set-StrictMode -Version Latest

# Well-known Advanced Audit Policy subcategory GUIDs (locale-independent)
$script:AuditGuidMap = @{
    'Security State Change'            = '{0CCE9210-69AE-11D9-BED3-505054503030}'
    'Security System Extension'        = '{0CCE9211-69AE-11D9-BED3-505054503030}'
    'Other System Events'              = '{0CCE9214-69AE-11D9-BED3-505054503030}'
    'Logon'                            = '{0CCE9215-69AE-11D9-BED3-505054503030}'
    'Logoff'                           = '{0CCE9216-69AE-11D9-BED3-505054503030}'
    'Account Lockout'                  = '{0CCE9217-69AE-11D9-BED3-505054503030}'
    'Special Logon'                    = '{0CCE921B-69AE-11D9-BED3-505054503030}'
    'Other Logon/Logoff Events'        = '{0CCE921C-69AE-11D9-BED3-505054503030}'
    'File System'                      = '{0CCE921D-69AE-11D9-BED3-505054503030}'
    'Handle Manipulation'              = '{0CCE9223-69AE-11D9-BED3-505054503030}'
    'Other Object Access Events'       = '{0CCE9227-69AE-11D9-BED3-505054503030}'
    'Sensitive Privilege Use'          = '{0CCE9228-69AE-11D9-BED3-505054503030}'
    'Process Creation'                 = '{0CCE922B-69AE-11D9-BED3-505054503030}'
    'Process Termination'              = '{0CCE922C-69AE-11D9-BED3-505054503030}'
    'Audit Policy Change'              = '{0CCE922F-69AE-11D9-BED3-505054503030}'
    'Filtering Platform Policy Change' = '{0CCE9233-69AE-11D9-BED3-505054503030}'
    'Other Policy Change Events'       = '{0CCE9234-69AE-11D9-BED3-505054503030}'
    'User Account Management'          = '{0CCE9235-69AE-11D9-BED3-505054503030}'
    'Computer Account Management'      = '{0CCE9236-69AE-11D9-BED3-505054503030}'
    'Security Group Management'        = '{0CCE9237-69AE-11D9-BED3-505054503030}'
    'Credential Validation'            = '{0CCE923F-69AE-11D9-BED3-505054503030}'
    'Kerberos Authentication Service'  = '{0CCE9242-69AE-11D9-BED3-505054503030}'
    'Removable Storage'                = '{0CCE9245-69AE-11D9-BED3-505054503030}'
    'Plug and Play Events'             = '{0CCE9248-69AE-11D9-BED3-505054503030}'
}

# Parent category GUIDs (locale-independent) — used when advanced override is not yet active
$script:AuditCategoryMap = @{
    'Process Creation'                 = '{6997984C-797A-11D9-BED3-505054503030}' # Detailed Tracking
    'Process Termination'              = '{6997984C-797A-11D9-BED3-505054503030}'
    'Logon'                            = '{69979849-797A-11D9-BED3-505054503030}'
    'Logoff'                           = '{69979849-797A-11D9-BED3-505054503030}'
    'Account Lockout'                  = '{69979849-797A-11D9-BED3-505054503030}'
    'Special Logon'                    = '{69979849-797A-11D9-BED3-505054503030}'
    'Other Logon/Logoff Events'        = '{69979849-797A-11D9-BED3-505054503030}'
    'File System'                      = '{6997984A-797A-11D9-BED3-505054503030}'
    'Handle Manipulation'              = '{6997984A-797A-11D9-BED3-505054503030}'
    'Other Object Access Events'       = '{6997984A-797A-11D9-BED3-505054503030}'
    'Removable Storage'                = '{6997984A-797A-11D9-BED3-505054503030}'
    'Sensitive Privilege Use'          = '{6997984B-797A-11D9-BED3-505054503030}'
    'Security State Change'            = '{69979848-797A-11D9-BED3-505054503030}'
    'Security System Extension'        = '{69979848-797A-11D9-BED3-505054503030}'
    'Other System Events'              = '{69979848-797A-11D9-BED3-505054503030}'
    'Audit Policy Change'              = '{6997984D-797A-11D9-BED3-505054503030}'
    'Filtering Platform Policy Change' = '{6997984D-797A-11D9-BED3-505054503030}'
    'Other Policy Change Events'       = '{6997984D-797A-11D9-BED3-505054503030}'
    'User Account Management'          = '{6997984E-797A-11D9-BED3-505054503030}'
    'Computer Account Management'      = '{6997984E-797A-11D9-BED3-505054503030}'
    'Security Group Management'        = '{6997984E-797A-11D9-BED3-505054503030}'
    'Credential Validation'            = '{69979850-797A-11D9-BED3-505054503030}'
    'Kerberos Authentication Service'  = '{69979850-797A-11D9-BED3-505054503030}'
    'Plug and Play Events'             = '{6997984C-797A-11D9-BED3-505054503030}'
}

function Resolve-LdaAuditTarget {
    param([Parameter(Mandatory)][string]$Subcategory)
    $key = $script:AuditGuidMap.Keys | Where-Object {
        $_ -eq $Subcategory -or $Subcategory -like "*$_*" -or $_ -like "*$Subcategory*"
    } | Select-Object -First 1
    if ($key) {
        return [pscustomobject]@{ Name = $key; Target = $script:AuditGuidMap[$key] }
    }
    if ($Subcategory -match '^\{[0-9A-Fa-f-]+\}$') {
        return [pscustomobject]@{ Name = $Subcategory; Target = $Subcategory }
    }
    return [pscustomobject]@{ Name = $Subcategory; Target = $Subcategory }
}

# Process-wide cache: avoid hammering auditpol from parallel workers
$script:AuditEnabledCache = @{}
$script:AuditEnvReady = $false

function Invoke-LdaAuditPol {
    <#
    .NOTES
      GUIDs must be quoted. Bare /subcategory:{GUID} is parsed by PowerShell as a scriptblock.
      Uses a named mutex so parallel runspaces do not race auditpol.exe.
    #>
    param([Parameter(Mandatory)][string[]]$Arguments)
    $mutex = $null
    try {
        $mutex = New-Object System.Threading.Mutex($false, 'Local\LDA_AuditPol')
        try { [void]$mutex.WaitOne(120000) } catch { }
        $tmpOut = Join-Path $env:TEMP ("lda_ap_{0}.txt" -f [guid]::NewGuid().ToString('N'))
        $tmpErr = Join-Path $env:TEMP ("lda_ap_{0}.err" -f [guid]::NewGuid().ToString('N'))
        try {
            $p = Start-Process -FilePath "$env:SystemRoot\System32\auditpol.exe" `
                -ArgumentList $Arguments `
                -Wait -PassThru -NoNewWindow `
                -RedirectStandardOutput $tmpOut `
                -RedirectStandardError $tmpErr
            $stdout = if (Test-Path $tmpOut) { Get-Content $tmpOut -Raw -ErrorAction SilentlyContinue } else { '' }
            $stderr = if (Test-Path $tmpErr) { Get-Content $tmpErr -Raw -ErrorAction SilentlyContinue } else { '' }
            return [pscustomobject]@{
                ExitCode = $p.ExitCode
                Output   = (($stdout + "`n" + $stderr).Trim())
            }
        }
        finally {
            Remove-Item $tmpOut, $tmpErr -Force -ErrorAction SilentlyContinue
        }
    }
    finally {
        if ($mutex) {
            try { [void]$mutex.ReleaseMutex() } catch { }
            $mutex.Dispose()
        }
    }
}

function Ensure-LdaAdvancedAuditOverride {
    param([Parameter(Mandatory)][string]$ExecutionId)
    $regPath = 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa'
    $name = 'SCENoApplyLegacyAuditPolicy'
    $prev = $null
    $existed = $false
    try {
        $item = Get-ItemProperty -Path $regPath -Name $name -ErrorAction SilentlyContinue
        if ($null -ne $item -and $null -ne $item.$name) {
            $existed = $true
            $prev = [int]$item.$name
        }
    }
    catch { }

    if (-not $existed -or $prev -ne 1) {
        New-ItemProperty -Path $regPath -Name $name -PropertyType DWord -Value 1 -Force | Out-Null
        if (Get-Command Register-LdaRollbackAction -ErrorAction SilentlyContinue) {
            Register-LdaRollbackAction -ExecutionId $ExecutionId -Type RegistryValue -Target $regPath -Marker $ExecutionId -Data @{
                ValueName = $name
                Previous  = $prev
                Existed   = $existed
            }
        }
        Write-LdaLog -Level INFO -Message 'Enabled SCENoApplyLegacyAuditPolicy=1 for Advanced Audit' -ExecutionId $ExecutionId
    }
}

function Ensure-LdaSecurityLogWritable {
    <#
    .SYNOPSIS
      Security log in Retain+Full silently drops all new events (including 4688/4720).
      Switch to Circular and bump size so generation/verification can work.
    #>
    param(
        [Parameter(Mandatory)][string]$ExecutionId,
        [string]$Channel = 'Security'
    )
    try {
        $log = Get-WinEvent -ListLog $Channel -ErrorAction Stop
    }
    catch {
        Write-LdaLog -Level WARN -Message "Cannot open log $Channel : $($_.Exception.Message)" -ExecutionId $ExecutionId
        return
    }

    $isFull = $false
    try { if ($log.PSObject.Properties['IsLogFull'] -and $log.IsLogFull) { $isFull = $true } } catch { }
    $mode = [string]$log.LogMode
    $prevSize = [long]$log.MaximumSizeInBytes
    $needFix = $isFull -or ($mode -eq 'Retain') -or ($mode -eq 'AutoBackup')

    if (-not $needFix) {
        Write-LdaLog -Level DEBUG -Message "Log $Channel OK mode=$mode size=$prevSize" -ExecutionId $ExecutionId
        return
    }

    $newSize = [math]::Max($prevSize, 64MB)
    if ($newSize -lt 128MB -and $isFull) { $newSize = 128MB }

    Write-LdaLog -Level WARN -Message "Log $Channel not writable (mode=$mode full=$isFull). Switching to Circular size=$newSize" -ExecutionId $ExecutionId

    if (Get-Command Register-LdaRollbackAction -ErrorAction SilentlyContinue) {
        Register-LdaRollbackAction -ExecutionId $ExecutionId -Type Custom -Target $Channel -Marker $ExecutionId -Data @{
            Action   = 'RestoreEventLog'
            Channel  = $Channel
            LogMode  = $mode
            MaxSize  = $prevSize
        }
    }

    try {
        $log.LogMode = 'Circular'
        $log.MaximumSizeInBytes = $newSize
        $log.SaveChanges()
    }
    catch {
        # Fallback via wevtutil (retention:false = circular)
        $rt = Start-Process -FilePath "$env:SystemRoot\System32\wevtutil.exe" `
            -ArgumentList @('sl', $Channel, '/retention:false', "/maxsize:$newSize") `
            -Wait -PassThru -NoNewWindow
        if ($rt.ExitCode -ne 0) {
            Write-LdaLog -Level ERROR -Message "Failed to fix $Channel log: $($_.Exception.Message)" -ExecutionId $ExecutionId
            return
        }
    }

    # If still full after mode change, clear is last resort for Security during tests
    try {
        $log2 = Get-WinEvent -ListLog $Channel -ErrorAction Stop
        $stillFull = $false
        try { if ($log2.PSObject.Properties['IsLogFull'] -and $log2.IsLogFull) { $stillFull = $true } } catch { }
        if ($stillFull) {
            Write-LdaLog -Level WARN -Message "Log $Channel still full after Circular — clearing for test run" -ExecutionId $ExecutionId
            $cl = Start-Process -FilePath "$env:SystemRoot\System32\wevtutil.exe" `
                -ArgumentList @('cl', $Channel) -Wait -PassThru -NoNewWindow
            if ($cl.ExitCode -ne 0) {
                Write-LdaLog -Level ERROR -Message "wevtutil cl $Channel failed exit=$($cl.ExitCode)" -ExecutionId $ExecutionId
            }
        }
    }
    catch {
        Write-LdaLog -Level WARN -Message "Post-fix log check failed: $($_.Exception.Message)" -ExecutionId $ExecutionId
    }
}

function Get-LdaAuditPolicy {
    [CmdletBinding()]
    param()
    if (-not (Test-LdaAdmin)) {
        throw 'Чтение auditpol требует прав администратора.'
    }
    $res = Invoke-LdaAuditPol -Arguments @('/get', '/category:*', '/r')
    if ($res.ExitCode -ne 0) {
        throw "auditpol /get failed: $($res.Output)"
    }
    $lines = @($res.Output -split "`r?`n" | Where-Object { $_ -and $_ -notmatch '^\s*$' })
    $rows = $lines | ConvertFrom-Csv -ErrorAction SilentlyContinue
    $result = @()
    foreach ($r in @($rows)) {
        $vals = @($r.PSObject.Properties | ForEach-Object { $_.Value })
        $name = ''
        $setting = ''
        $guid = ''
        foreach ($p in $r.PSObject.Properties) {
            if ($p.Name -match 'Subcategory|Подкатегор') { $name = [string]$p.Value }
            if ($p.Name -match 'Inclusion|Setting|Параметр|настрой') { $setting = [string]$p.Value }
            if ($p.Name -match 'GUID') { $guid = [string]$p.Value }
        }
        if (-not $name -and $vals.Count -ge 3) {
            $name = [string]$vals[2]
            $setting = [string]$vals[$vals.Count - 1]
        }
        if ($name -or $guid) {
            $result += [pscustomobject]@{
                Subcategory = if ($name) { $name.Trim() } else { '' }
                Guid        = if ($guid) { $guid.Trim() } else { '' }
                Setting     = if ($setting) { $setting.Trim() } else { '' }
            }
        }
    }
    return $result
}

function Save-LdaAuditSnapshot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ExecutionId,
        [string[]]$Subcategories
    )
    $items = @()
    foreach ($s in @($Subcategories)) {
        $resolved = Resolve-LdaAuditTarget -Subcategory $s
        $res = Invoke-LdaAuditPol -Arguments @('/get', "/subcategory:$($resolved.Target)")
        $setting = 'Unknown'
        if ($res.Output -match 'Success|Успех') { $setting = 'Success' }
        elseif ($res.Output -match 'No Auditing|Нет') { $setting = 'No Auditing' }
        $items += [pscustomobject]@{
            Subcategory = $resolved.Name
            Guid        = $resolved.Target
            Setting     = $setting
        }
    }
    $path = Join-Path (Get-LdaStatePath -ExecutionId $ExecutionId) 'audit-snapshot.json'
    $payload = [ordered]@{
        CapturedAt    = (Get-Date).ToString('o')
        ExecutionId   = $ExecutionId
        Subcategories = @($items)
        Requested     = @($Subcategories)
    }
    [System.IO.File]::WriteAllText($path, ($payload | ConvertTo-Json -Depth 6), [System.Text.UTF8Encoding]::new($false))
    return $path
}

function Enable-LdaAuditSubcategory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Subcategory,
        [switch]$Success,
        [switch]$Failure
    )
    if (-not $Success -and -not $Failure) { $Success = $true }
    $resolved = Resolve-LdaAuditTarget -Subcategory $Subcategory
    $cacheKey = "$($resolved.Target)|S=$Success|F=$Failure"
    if ($script:AuditEnabledCache.ContainsKey($cacheKey)) {
        return
    }

    # Also enable parent category — needed when SCENoApplyLegacyAuditPolicy is not yet active (pre-reboot)
    $parentKey = $script:AuditCategoryMap.Keys | Where-Object {
        $_ -eq $resolved.Name -or $_ -eq $Subcategory
    } | Select-Object -First 1
    if ($parentKey) {
        $catGuid = $script:AuditCategoryMap[$parentKey]
        $catCache = "CAT:$catGuid|S=$Success|F=$Failure"
        if (-not $script:AuditEnabledCache.ContainsKey($catCache)) {
            $catArgs = @('/set', "/category:$catGuid")
            if ($Success) { $catArgs += '/success:enable' }
            if ($Failure) { $catArgs += '/failure:enable' }
            $catRes = Invoke-LdaAuditPol -Arguments $catArgs
            if ($catRes.ExitCode -ne 0) {
                Write-LdaLog -Level WARN -Message "Audit category enable $($catGuid): $($catRes.Output)"
            }
            else {
                Write-LdaLog -Level INFO -Message "Audit category enabled: $parentKey via $catGuid"
                $script:AuditEnabledCache[$catCache] = $true
            }
        }
    }

    $args = @('/set', "/subcategory:$($resolved.Target)")
    if ($Success) { $args += '/success:enable' }
    if ($Failure) { $args += '/failure:enable' }
    $res = Invoke-LdaAuditPol -Arguments $args
    if ($res.ExitCode -ne 0) {
        throw "Не удалось включить аудит '$($resolved.Name)' ($($resolved.Target)): $($res.Output)"
    }
    $script:AuditEnabledCache[$cacheKey] = $true
    Write-LdaLog -Level INFO -Message "Audit enabled: $($resolved.Name) via $($resolved.Target)"
}

function Restore-LdaAuditSnapshot {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$ExecutionId)
    $path = Join-Path (Get-LdaStatePath -ExecutionId $ExecutionId) 'audit-snapshot.json'
    if (-not (Test-Path $path)) {
        return [pscustomobject]@{ Restored = $false; Conflicts = @(); Message = 'Снимок аудита отсутствует' }
    }
    $snap = Get-Content $path -Raw -Encoding UTF8 | ConvertFrom-Json
    $conflicts = @()
    $restored = @()
    foreach ($item in @($snap.Subcategories)) {
        $target = if ($item.Guid) { [string]$item.Guid } else { (Resolve-LdaAuditTarget -Subcategory ([string]$item.Subcategory)).Target }
        if (-not $target) { continue }
        $wanted = [string]$item.Setting
        $successEnable = ($wanted -match 'Success|Успех')
        $failureEnable = ($wanted -match 'Failure|Отказ')
        if ($wanted -match 'No Auditing|Нет|Unknown') {
            # Unknown: disable success to restore conservative default only if was No Auditing
            if ($wanted -match 'No Auditing|Нет') {
                $successEnable = $false
                $failureEnable = $false
            }
        }
        $args = @('/set', "/subcategory:$target")
        $args += $(if ($successEnable) { '/success:enable' } else { '/success:disable' })
        $args += $(if ($failureEnable) { '/failure:enable' } else { '/failure:disable' })
        $res = Invoke-LdaAuditPol -Arguments $args
        if ($res.ExitCode -ne 0) { $conflicts += "Restore failed $target : $($res.Output)" }
        else { $restored += $target }
    }
    # Allow subsequent batches to re-enable policies after restore
    $script:AuditEnabledCache = @{}
    $script:AuditEnvReady = $false
    return [pscustomobject]@{
        Restored  = (@($restored).Count -gt 0)
        Items     = $restored
        Conflicts = $conflicts
        Message   = "Восстановлено: $(@($restored).Count)"
    }
}

function Initialize-LdaAuditForEvent {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Event,
        [Parameter(Mandatory)][string]$ExecutionId,
        [switch]$SkipEnvironment
    )
    $subs = @($Event.AuditPolicy | Where-Object { $_ })
    if (@($subs).Count -eq 0) {
        return [pscustomobject]@{ Enabled = @(); SnapshotPath = $null }
    }

    if (-not $SkipEnvironment) {
        Ensure-LdaAdvancedAuditOverride -ExecutionId $ExecutionId
        Ensure-LdaSecurityLogWritable -ExecutionId $ExecutionId -Channel 'Security'
    }
    $snap = $null
    if (-not $SkipEnvironment) {
        $snap = Save-LdaAuditSnapshot -ExecutionId $ExecutionId -Subcategories $subs
    }
    $enabled = @()
    foreach ($s in $subs) {
        try {
            Enable-LdaAuditSubcategory -Subcategory $s -Success
            $enabled += $s
        }
        catch {
            Write-LdaLog -Level WARN -Message "Audit enable skipped for '$s': $($_.Exception.Message)" -ExecutionId $ExecutionId
        }
    }
    if (-not $SkipEnvironment) {
        Start-Sleep -Milliseconds 200
    }
    return [pscustomobject]@{ Enabled = $enabled; SnapshotPath = $snap }
}

function Initialize-LdaAuditForBatch {
    <#
    .SYNOPSIS
      One-shot audit prep for a batch: SCE override, Security log, unique subcategories.
      Prevents parallel workers from repeatedly calling auditpol for the same policies.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object[]]$Events,
        [Parameter(Mandatory)][string]$BatchId
    )
    if (-not (Test-LdaAdmin)) {
        return [pscustomobject]@{ Enabled = @(); SnapshotPath = $null; Skipped = $true }
    }

    $null = New-LdaRollbackJournal -ExecutionId $BatchId
    Ensure-LdaAdvancedAuditOverride -ExecutionId $BatchId
    Ensure-LdaSecurityLogWritable -ExecutionId $BatchId -Channel 'Security'

    $subs = @()
    foreach ($e in @($Events)) {
        if ($e.AuditPolicy) { $subs += @($e.AuditPolicy | Where-Object { $_ }) }
    }
    $subs = @($subs | Select-Object -Unique)
    if (@($subs).Count -eq 0) {
        $script:AuditEnvReady = $true
        return [pscustomobject]@{ Enabled = @(); SnapshotPath = $null; Skipped = $false }
    }

    $snap = Save-LdaAuditSnapshot -ExecutionId $BatchId -Subcategories $subs
    Register-LdaRollbackAction -ExecutionId $BatchId -Type AuditPolicy -Target 'auditpol' -Marker $BatchId
    $enabled = @()
    foreach ($s in $subs) {
        try {
            Enable-LdaAuditSubcategory -Subcategory $s -Success
            $enabled += $s
        }
        catch {
            Write-LdaLog -Level WARN -Message "Batch audit enable skipped for '$s': $($_.Exception.Message)" -ExecutionId $BatchId
        }
    }
    Start-Sleep -Milliseconds 250
    $script:AuditEnvReady = $true
    Write-LdaLog -Level INFO -Message ("Batch audit ready: {0} subcategories" -f @($enabled).Count) -ExecutionId $BatchId
    return [pscustomobject]@{ Enabled = $enabled; SnapshotPath = $snap; Skipped = $false }
}

Export-ModuleMember -Function @(
    'Resolve-LdaAuditTarget',
    'Invoke-LdaAuditPol',
    'Ensure-LdaAdvancedAuditOverride',
    'Ensure-LdaSecurityLogWritable',
    'Get-LdaAuditPolicy',
    'Save-LdaAuditSnapshot',
    'Enable-LdaAuditSubcategory',
    'Restore-LdaAuditSnapshot',
    'Initialize-LdaAuditForEvent',
    'Initialize-LdaAuditForBatch'
)
