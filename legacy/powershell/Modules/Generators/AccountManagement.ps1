# Account management generators (Security Auditing)

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4720' -Description 'Create local user' -Handler {
    param($Context)
    $u = New-LdaLocalUser -ExecutionId $Context.ExecutionId
    return @{ Success = $true; Status = 'GENERATED'; Message = "Создан пользователь $($u.Name)"; Marker = $u.Name }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4722' -Description 'Enable user' -Handler {
    param($Context)
    $u = New-LdaLocalUser -ExecutionId $Context.ExecutionId -Disabled
    Set-LdaLocalUserState -Name $u.Name -State Enable
    return @{ Success = $true; Status = 'GENERATED'; Message = "Включён $($u.Name)"; Marker = $u.Name }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4725' -Description 'Disable user' -Handler {
    param($Context)
    $u = New-LdaLocalUser -ExecutionId $Context.ExecutionId
    Set-LdaLocalUserState -Name $u.Name -State Disable
    return @{ Success = $true; Status = 'GENERATED'; Message = "Отключён $($u.Name)"; Marker = $u.Name }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4726' -Description 'Delete user' -Handler {
    param($Context)
    $u = New-LdaLocalUser -ExecutionId $Context.ExecutionId
    # Event is the deletion of TEMP user only
    Remove-LdaLocalUser -Name $u.Name
    return @{ Success = $true; Status = 'GENERATED'; Message = "Удалён временный $($u.Name)"; Marker = $u.Name }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4738' -Description 'Change user' -Handler {
    param($Context)
    $u = New-LdaLocalUser -ExecutionId $Context.ExecutionId
    $fn = "Lda $($Context.ExecutionId.Substring([Math]::Max(0,$Context.ExecutionId.Length-10)))"
    if ($fn.Length -gt 48) { $fn = $fn.Substring(0, 48) }
    Set-LocalUser -Name $u.Name -FullName $fn -Description $fn -ErrorAction Stop
    return @{ Success = $true; Status = 'GENERATED'; Message = "Изменён $($u.Name)"; Marker = $u.Name }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4723' -Description 'Change password' -Handler {
    param($Context)
    $u = New-LdaLocalUser -ExecutionId $Context.ExecutionId
    $newPwd = New-LdaTempPassword
    Set-LocalUser -Name $u.Name -Password $newPwd -ErrorAction Stop
    return @{ Success = $true; Status = 'GENERATED'; Message = "Смена пароля $($u.Name)"; Marker = $u.Name }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4724' -Description 'Reset password' -Handler {
    param($Context)
    $u = New-LdaLocalUser -ExecutionId $Context.ExecutionId
    $newPwd = New-LdaTempPassword
    Set-LocalUser -Name $u.Name -Password $newPwd -ErrorAction Stop
    return @{ Success = $true; Status = 'GENERATED'; Message = "Сброс пароля $($u.Name)"; Marker = $u.Name }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4732' -Description 'Add to local group' -Handler {
    param($Context)
    $u = New-LdaLocalUser -ExecutionId $Context.ExecutionId
    $g = New-LdaLocalGroup -ExecutionId $Context.ExecutionId
    Add-LdaLocalGroupMember -Group $g -Member $u.Name
    return @{ Success = $true; Status = 'GENERATED'; Message = "Добавлен $($u.Name) в $g"; Marker = $u.Name }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4740' -Description 'Account lockout' -Handler {
    param($Context)
    # Snapshot lockout policy via net accounts, temporarily lower threshold for TEMP user only
    $u = New-LdaLocalUser -ExecutionId $Context.ExecutionId
    $prev = & net accounts 2>$null | Out-String
    try {
        & net accounts /lockoutthreshold:3 /lockoutduration:1 /lockoutwindow:1 | Out-Null
        $bad = ConvertTo-SecureString 'WrongPassword!12345' -AsPlainText -Force
        $cred = New-Object System.Management.Automation.PSCredential ("$env:COMPUTERNAME\$($u.Name)", $bad)
        1..5 | ForEach-Object {
            try {
                Start-Process -FilePath 'cmd.exe' -ArgumentList '/c exit' -Credential $cred -NoNewWindow -Wait -ErrorAction Stop | Out-Null
            }
            catch { }
        }
        return @{ Success = $true; Status = 'GENERATED'; Message = "Попытка lockout $($u.Name)"; Marker = $u.Name }
    }
    finally {
        # Restore default-ish threshold (best-effort; full restore from snapshot preferred)
        & net accounts /lockoutthreshold:0 2>$null | Out-Null
        try { Unlock-LocalUser -Name $u.Name -ErrorAction SilentlyContinue } catch { }
        Write-LdaLog -Level DEBUG -Message "Prev net accounts captured ($($prev.Length) chars)" -ExecutionId $Context.ExecutionId
    }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4728' -Description 'Global group member' -Handler {
    param($Context)
    if (-not $Context.DomainConsent -or -not (Test-LdaDomainJoin)) {
        return @{ Success = $false; Status = 'SKIPPED'; Message = 'Требуется Domain Mode и согласие на операции AD'; Error = 'DOMAIN_REQUIRED' }
    }
    try {
        $obj = New-LdaDomainObject -ExecutionId $Context.ExecutionId -Consent -ObjectType User
        $grp = New-LdaDomainObject -ExecutionId $Context.ExecutionId -Consent -ObjectType Group
        Add-ADGroupMember -Identity $grp.Name -Members $obj.Name -ErrorAction Stop
        return @{ Success = $true; Status = 'GENERATED'; Message = "Добавлен в global/universal группу $($grp.Name)"; Marker = $obj.Name }
    }
    catch {
        return @{ Success = $false; Status = 'FAILED'; Message = $_.Exception.Message; Error = $_.Exception.Message }
    }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4756' -Description 'Universal group member' -Handler {
    param($Context)
    if (-not $Context.DomainConsent -or -not (Test-LdaDomainJoin)) {
        return @{ Success = $false; Status = 'SKIPPED'; Message = 'Требуется Domain Mode и согласие на операции AD'; Error = 'DOMAIN_REQUIRED' }
    }
    try {
        $obj = New-LdaDomainObject -ExecutionId $Context.ExecutionId -Consent -ObjectType User
        $grp = New-LdaDomainObject -ExecutionId $Context.ExecutionId -Consent -ObjectType Group
        Add-ADGroupMember -Identity $grp.Name -Members $obj.Name -ErrorAction Stop
        return @{ Success = $true; Status = 'GENERATED'; Message = "Universal group $($grp.Name)"; Marker = $obj.Name }
    }
    catch {
        return @{ Success = $false; Status = 'FAILED'; Message = $_.Exception.Message; Error = $_.Exception.Message }
    }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4741' -Description 'Computer account' -Handler {
    param($Context)
    if (-not $Context.DomainConsent -or -not (Test-LdaDomainJoin)) {
        return @{ Success = $false; Status = 'SKIPPED'; Message = 'Требуется Domain Mode и согласие'; Error = 'DOMAIN_REQUIRED' }
    }
    try {
        $c = New-LdaDomainObject -ExecutionId $Context.ExecutionId -Consent -ObjectType Computer
        return @{ Success = $true; Status = 'GENERATED'; Message = "Computer $($c.Name)"; Marker = $c.Name }
    }
    catch {
        return @{ Success = $false; Status = 'FAILED'; Message = $_.Exception.Message; Error = $_.Exception.Message }
    }
}
