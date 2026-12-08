# Lda Core Engine - Active Directory and local account management
# UTF-8

function ConvertTo-LdaPlainText {
    param([Parameter(Mandatory)][securestring]$SecureString)
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($SecureString)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}

function Test-LdaDomainJoined {
    [CmdletBinding()]
    param()
    $cs = Get-CimInstance Win32_ComputerSystem
    return [pscustomobject]@{
        IsJoined = ($cs.PartOfDomain -eq $true)
        Domain   = $cs.Domain
        Role     = $cs.DomainRole
    }
}

function Test-LdaDomainJoin {
    (Test-LdaDomainJoined).IsJoined
}

function Get-LdaDomainInfo {
    $dj = Test-LdaDomainJoined
    [pscustomobject]@{
        IsDomainJoined  = $dj.IsJoined
        Domain          = $dj.Domain
        DomainController = $null
        ConsentRequired = $true
    }
}

function Test-LdaDomainOperationAllowed {
    [CmdletBinding()]
    param(
        [switch]$Consent,
        [string]$TestOuDn
    )

    $domain = Test-LdaDomainJoined
    if (-not $domain.IsJoined) {
        return [pscustomobject]@{ allowed = $false; reason = 'Machine is not domain-joined' }
    }

    $settingsPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'Config\settings.json'
    $settings = Get-Content $settingsPath -Raw | ConvertFrom-Json
    $needConsent = $true
    if ($settings.domain -and $settings.domain.requireExplicitConsent -eq $false) {
        $needConsent = $false
    }
    if (-not $settings.domain.enabled) {
        return [pscustomobject]@{ allowed = $false; reason = 'Domain mode disabled in settings' }
    }
    if ($needConsent -and -not $Consent) {
        return [pscustomobject]@{ allowed = $false; reason = 'Domain operations require -Consent flag' }
    }

    $ou = $TestOuDn
    if (-not $ou -and $settings.domain) { $ou = $settings.domain.testOuDn }
    if (-not $ou) {
        return [pscustomobject]@{ allowed = $false; reason = 'testOuDn is not configured' }
    }

    return [pscustomobject]@{ allowed = $true; testOuDn = $ou; domain = $domain.Domain }
}

function Get-LdaTempObjectName {
    param(
        [Parameter(Mandatory)][string]$Prefix,
        [Parameter(Mandatory)][string]$ExecutionId,
        [string]$Suffix = ''
    )
    $alnum = ($ExecutionId -replace '[^a-zA-Z0-9]', '')
    $tail = if ($alnum.Length -gt 8) { $alnum.Substring($alnum.Length - 8) } else { $alnum }
    $name = "$Prefix$tail$Suffix"
    if ($name.Length -gt 20) { $name = $name.Substring(0, 20) }
    return $name
}

function New-LdaTempPassword {
    param([int]$Length = 24)
    if ($Length -lt 12) { $Length = 12 }
    $chars = (48..57) + (65..90) + (97..122) + @(33, 35, 36, 37, 63, 64)
    $pwd = -join ($chars | Get-Random -Count $Length | ForEach-Object { [char]$_ })
    if ($pwd -notmatch '[A-Z]') { $pwd = 'A' + $pwd.Substring(1) }
    if ($pwd -notmatch '[a-z]') { $pwd = $pwd.Substring(0, 1) + 'a' + $pwd.Substring(2) }
    if ($pwd -notmatch '[0-9]') { $pwd = $pwd.Substring(0, 2) + '7' + $pwd.Substring(3) }
    if ($pwd -notmatch '[^a-zA-Z0-9]') { $pwd = $pwd.Substring(0, 3) + '@' + $pwd.Substring(4) }
    return ConvertTo-SecureString -String $pwd -AsPlainText -Force
}

function New-LdaLocalUserName {
    param(
        [Parameter(Mandatory)][string]$ExecutionId,
        [string]$Suffix = 'u'
    )
    Get-LdaTempObjectName -Prefix 'Lda_' -ExecutionId $ExecutionId -Suffix $Suffix
}

function New-LdaLocalUser {
    [CmdletBinding()]
    param(
        [string]$ExecutionId,
        [string]$Name,
        [securestring]$Password,
        [string]$Description = 'Lda temporary user',
        [switch]$Disabled
    )

    if (-not $ExecutionId) { $ExecutionId = New-LdaExecutionId }
    if (-not $Name) { $Name = New-LdaLocalUserName -ExecutionId $ExecutionId }
    if (-not $Password) { $Password = New-LdaTempPassword }
    if ($Name -notlike 'Lda_*') {
        throw "Local user name must use Lda_ prefix: $Name"
    }

    # LocalUser Description max length is 48 characters on Windows
    $desc = "Lda $($ExecutionId.Substring([Math]::Max(0, $ExecutionId.Length - 12)))"
    if ($desc.Length -gt 48) { $desc = $desc.Substring(0, 48) }
    if (Get-Command New-LocalUser -ErrorAction SilentlyContinue) {
        New-LocalUser -Name $Name -Password $Password -Description $desc `
            -PasswordNeverExpires -UserMayNotChangePassword -AccountNeverExpires -ErrorAction Stop | Out-Null
        if ($Disabled) { Disable-LocalUser -Name $Name -ErrorAction SilentlyContinue }
    }
    else {
        $plain = ConvertTo-LdaPlainText -SecureString $Password
        try {
            & net.exe user $Name $plain /add "/comment:$desc" /expires:never 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) { throw "net user add failed for $Name" }
            if ($Disabled) { & net.exe user $Name /active:no 2>&1 | Out-Null }
        }
        finally { $plain = $null }
    }

    if (Get-Command Register-LdaRollbackAction -ErrorAction SilentlyContinue) {
        Register-LdaRollbackAction -ExecutionId $ExecutionId -Type LocalUser -Target $Name -Marker $ExecutionId
    }

    return [pscustomobject]@{ Name = $Name; Password = $Password; ExecutionId = $ExecutionId }
}

function Remove-LdaLocalUser {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)

    if ($Name -notlike 'Lda_*') {
        throw "Refusing to remove non-Lda user: $Name"
    }
    if (Get-Command Remove-LocalUser -ErrorAction SilentlyContinue) {
        Remove-LocalUser -Name $Name -ErrorAction SilentlyContinue
    }
    else {
        & net.exe user $Name /delete 2>&1 | Out-Null
    }
}

function Set-LdaLocalUserEnabled {
    param([string]$Name, [bool]$Enabled)

    if (Get-Command Enable-LocalUser, Disable-LocalUser -ErrorAction SilentlyContinue) {
        if ($Enabled) { Enable-LocalUser -Name $Name } else { Disable-LocalUser -Name $Name }
        return
    }
    $flag = if ($Enabled) { 'yes' } else { 'no' }
    & net.exe user $Name "/active:$flag" 2>&1 | Out-Null
}

function Set-LdaLocalUserState {
    param(
        [Parameter(Mandatory)][string]$Name,
        [ValidateSet('Enable', 'Disable')][string]$State
    )
    Set-LdaLocalUserEnabled -Name $Name -Enabled ($State -eq 'Enable')
}

function New-LdaLocalGroup {
    param(
        [string]$ExecutionId,
        [string]$Name,
        [string]$Description = 'Lda temp group'
    )
    if (-not $ExecutionId) { $ExecutionId = New-LdaExecutionId }
    if (-not $Name) { $Name = New-LdaLocalUserName -ExecutionId $ExecutionId -Suffix 'g' }
    if ($Name -notlike 'Lda_*') {
        throw "Local group name must use Lda_ prefix: $Name"
    }
    $desc = "Lda $($ExecutionId.Substring([Math]::Max(0, $ExecutionId.Length - 12)))"
    if ($desc.Length -gt 48) { $desc = $desc.Substring(0, 48) }
    if (Get-Command New-LocalGroup -ErrorAction SilentlyContinue) {
        New-LocalGroup -Name $Name -Description $desc -ErrorAction Stop | Out-Null
    }
    else {
        & net.exe localgroup $Name /add "/comment:$desc" 2>&1 | Out-Null
    }
    if (Get-Command Register-LdaRollbackAction -ErrorAction SilentlyContinue) {
        Register-LdaRollbackAction -ExecutionId $ExecutionId -Type LocalGroup -Target $Name -Marker $ExecutionId
    }
    return $Name
}

function Remove-LdaLocalGroup {
    param([string]$Name)
    if (Get-Command Remove-LocalGroup -ErrorAction SilentlyContinue) {
        Remove-LocalGroup -Name $Name -ErrorAction SilentlyContinue
    }
    else {
        & net.exe localgroup $Name /delete 2>&1 | Out-Null
    }
}

function Add-LdaLocalGroupMember {
    param([string]$Group, [string]$Member)
    if (Get-Command Add-LocalGroupMember -ErrorAction SilentlyContinue) {
        Add-LocalGroupMember -Group $Group -Member $Member -ErrorAction Stop
    }
    else {
        & net.exe localgroup $Group $Member /add 2>&1 | Out-Null
    }
}

function New-LdaDomainObject {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ExecutionId,
        [Parameter(Mandatory)][switch]$Consent,
        [Parameter(Mandatory)][ValidateSet('User', 'Group', 'Computer')][string]$ObjectType,
        [string]$Name,
        [string]$TestOuDn
    )

    $check = Test-LdaDomainOperationAllowed -Consent:$Consent -TestOuDn $TestOuDn
    if (-not $check.allowed) {
        throw $check.reason
    }
    if (-not (Get-Command New-ADUser -ErrorAction SilentlyContinue)) {
        throw 'ActiveDirectory module is not available'
    }

    if (-not $Name) {
        $Name = Get-LdaTempObjectName -Prefix 'Lda_' -ExecutionId $ExecutionId -Suffix 'd'
    }
    $ou = $check.testOuDn

    switch ($ObjectType) {
        'User' {
            $pwd = ConvertTo-SecureString -String ((New-Guid).Guid) -AsPlainText -Force
            New-ADUser -Name $Name -SamAccountName $Name -Path $ou -AccountPassword $pwd -Enabled $true -ErrorAction Stop
            $dn = (Get-ADUser -Identity $Name).DistinguishedName
        }
        'Group' {
            New-ADGroup -Name $Name -GroupScope Universal -Path $ou -ErrorAction Stop
            $dn = (Get-ADGroup -Identity $Name).DistinguishedName
        }
        'Computer' {
            New-ADComputer -Name $Name -Path $ou -ErrorAction Stop
            $dn = (Get-ADComputer -Identity $Name).DistinguishedName
        }
    }

    if (Get-Command Register-LdaRollbackAction -ErrorAction SilentlyContinue) {
        Register-LdaRollbackAction -ExecutionId $ExecutionId -Type ADObject -Target $dn -Marker $ExecutionId -Data @{ Consent = $true }
    }
    return [pscustomobject]@{ Name = $Name; DistinguishedName = $dn; testOuDn = $ou }
}

Export-ModuleMember -Function @(
    'ConvertTo-LdaPlainText',
    'Test-LdaDomainJoined',
    'Test-LdaDomainJoin',
    'Get-LdaDomainInfo',
    'Test-LdaDomainOperationAllowed',
    'Get-LdaTempObjectName',
    'New-LdaTempPassword',
    'New-LdaLocalUserName',
    'New-LdaLocalUser',
    'Remove-LdaLocalUser',
    'Set-LdaLocalUserEnabled',
    'Set-LdaLocalUserState',
    'New-LdaLocalGroup',
    'Remove-LdaLocalGroup',
    'Add-LdaLocalGroupMember',
    'New-LdaDomainObject'
)