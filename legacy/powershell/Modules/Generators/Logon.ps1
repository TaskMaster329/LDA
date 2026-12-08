function Invoke-LdaCredentialLogon {
    param($UserName, [SecureString]$Password, [switch]$ExpectFail)
    $cred = New-Object System.Management.Automation.PSCredential ("$env:COMPUTERNAME\$UserName", $Password)
    try {
        $p = Start-Process -FilePath 'cmd.exe' -ArgumentList '/c whoami & exit 0' -Credential $cred -PassThru -WindowStyle Hidden -Wait -ErrorAction Stop
        if ($ExpectFail) { return $false }
        return $true
    }
    catch {
        if ($ExpectFail) { return $true }
        throw
    }
}
# Visible to parallel runspaces / handlers outside generator script scope
Set-Item -Path 'function:global:Invoke-LdaCredentialLogon' -Value ${function:Invoke-LdaCredentialLogon}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4624' -Description 'Successful logon' -Handler {
    param($Context)
    $u = New-LdaLocalUser -ExecutionId $Context.ExecutionId
    $ok = Invoke-LdaCredentialLogon -UserName $u.Name -Password $u.Password
    return @{ Success = $ok; Status = $(if ($ok) { 'GENERATED' } else { 'FAILED' }); Message = "Logon $($u.Name)"; Marker = $u.Name }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4625' -Description 'Failed logon' -Handler {
    param($Context)
    $u = New-LdaLocalUser -ExecutionId $Context.ExecutionId
    $bad = ConvertTo-SecureString 'DefinitelyWrong!Pass99' -AsPlainText -Force
    $null = Invoke-LdaCredentialLogon -UserName $u.Name -Password $bad -ExpectFail
    return @{ Success = $true; Status = 'GENERATED'; Message = "Failed logon $($u.Name)"; Marker = $u.Name }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4634' -Description 'Logoff' -Handler {
    param($Context)
    $u = New-LdaLocalUser -ExecutionId $Context.ExecutionId
    $null = Invoke-LdaCredentialLogon -UserName $u.Name -Password $u.Password
    Start-Sleep -Seconds 2
    return @{ Success = $true; Status = 'GENERATED'; Message = "Logon/logoff cycle $($u.Name)"; Marker = $u.Name }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4647' -Description 'User initiated logoff' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = '4647 обычно требует интерактивного логоффа пользователя'; Error = 'MANUAL' }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4672' -Description 'Special privileges' -Handler {
    param($Context)
    $u = New-LdaLocalUser -ExecutionId $Context.ExecutionId
    try {
        Add-LocalGroupMember -Group 'Administrators' -Member $u.Name -ErrorAction Stop
        & $Context.RegisterRollback 'Custom' "RemoveAdmin:$($u.Name)" @{ Group = 'Administrators'; Member = $u.Name }
        $null = Invoke-LdaCredentialLogon -UserName $u.Name -Password $u.Password
        return @{ Success = $true; Status = 'GENERATED'; Message = "Privileged logon $($u.Name)"; Marker = $u.Name }
    }
    finally {
        try { Remove-LocalGroupMember -Group 'Administrators' -Member $u.Name -ErrorAction SilentlyContinue } catch { }
    }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4776' -Description 'Credential validation' -Handler {
    param($Context)
    $u = New-LdaLocalUser -ExecutionId $Context.ExecutionId
    $null = Invoke-LdaCredentialLogon -UserName $u.Name -Password $u.Password
    return @{ Success = $true; Status = 'GENERATED'; Message = "Credential validation $($u.Name)"; Marker = $u.Name }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4771' -Description 'Kerberos preauth failed' -Handler {
    param($Context)
    if (-not $Context.DomainConsent -or -not (Test-LdaDomainJoin)) {
        return @{ Success = $false; Status = 'SKIPPED'; Message = 'Kerberos 4771 требует домен'; Error = 'DOMAIN_REQUIRED' }
    }
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = 'Выполните неуспешный Kerberos-вход тестовой доменной УЗ на DC'; Error = 'MANUAL' }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4778' -Description 'Session reconnect' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = 'Требуется RDP reconnect'; Error = 'MANUAL' }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4779' -Description 'Session disconnect' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = 'Требуется RDP disconnect'; Error = 'MANUAL' }
}
