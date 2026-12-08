# Lda Core Engine - Core module
# UTF-8

$script:LdaRoot = $null
$script:LdaSettings = $null
$script:LdaLogLevels = @{ DEBUG = 0; INFO = 1; WARN = 2; ERROR = 3 }

function Get-LdaRoot {
    [CmdletBinding()]
    param()
    if (-not $script:LdaRoot) {
        $script:LdaRoot = Split-Path -Parent $PSScriptRoot
    }
    return $script:LdaRoot
}

function Set-LdaRoot {
    param([Parameter(Mandatory)][string]$Path)
    $script:LdaRoot = $Path
}

function Get-LdaVersion {
    [CmdletBinding()]
    param()
    $versionFile = Join-Path (Get-LdaRoot) 'VERSION'
    if (Test-Path -LiteralPath $versionFile) {
        return (Get-Content -LiteralPath $versionFile -Raw).Trim()
    }
  return '0.0.0'
}

function New-LdaExecutionId {
    [CmdletBinding()]
    param()
    $stamp = Get-Date -Format 'yyyyMMddHHmmss'
    $rand = Get-Random -Minimum 1000 -Maximum 9999
    return "LDA-$stamp-$rand"
}

function Write-LdaLog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('DEBUG', 'INFO', 'WARN', 'ERROR')]
        [string]$Level,

        [Parameter(Mandatory)]
        [string]$Message,

        [string]$ExecutionId,

        [string]$Category = 'Core',

        [object]$Data
    )

    $settings = Get-LdaSettings
    $minLevel = if ($settings.logging.level) { $settings.logging.level } else { 'INFO' }
    if ($script:LdaLogLevels[$Level] -lt $script:LdaLogLevels[$minLevel]) {
        return
    }

    $root = Get-LdaRoot
    $logDir = Join-Path $root 'Logs'
    if (-not (Test-Path -LiteralPath $logDir)) {
        New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    }

    $entry = [ordered]@{
        timestamp   = (Get-Date).ToString('o')
        level       = $Level
        category    = $Category
        message     = $Message
        executionId = $ExecutionId
    }
    if ($null -ne $Data) {
        $entry.data = $Data
    }

    $line = ($entry | ConvertTo-Json -Compress -Depth 6)
    $logFile = Join-Path $logDir ("lda_{0:yyyyMMdd}.log" -f (Get-Date))
    Add-Content -LiteralPath $logFile -Value $line -Encoding UTF8

    $color = switch ($Level) {
        'DEBUG' { 'DarkGray' }
        'INFO'  { 'Cyan' }
        'WARN'  { 'Yellow' }
        'ERROR' { 'Red' }
    }
    $prefix = if ($ExecutionId) { "[$ExecutionId] " } else { '' }
    Write-Verbose "Lda $Level`: $prefix$Message" -Verbose
    if ($Level -eq 'ERROR') {
        Write-Host "Lda ERROR: $prefix$Message" -ForegroundColor $color
    }
}

function Test-LdaAdmin {
    [CmdletBinding()]
    param()
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $p = [Security.Principal.WindowsPrincipal]::new($id)
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-LdaOSInfo {
    [CmdletBinding()]
    param()
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue
    return [pscustomobject]@{
        ComputerName   = $env:COMPUTERNAME
        UserName       = $env:USERNAME
        OSName         = if ($os) { $os.Caption } else { [Environment]::OSVersion.VersionString }
        OSVersion      = if ($os) { $os.Version } else { [Environment]::OSVersion.Version.ToString() }
        Build          = if ($os) { $os.BuildNumber } else { '' }
        Architecture   = if ($os) { $os.OSArchitecture } else { $env:PROCESSOR_ARCHITECTURE }
        Domain         = if ($cs) { $cs.Domain } else { $env:USERDOMAIN }
        DomainRole     = if ($cs) { $cs.DomainRole } else { $null }
        IsDomainJoined = [bool]($cs -and $cs.PartOfDomain)
        IsAdmin        = (Test-LdaAdmin)
        PowerShell     = $PSVersionTable.PSVersion.ToString()
        LdaVersion = Get-LdaVersion
        OSCaption      = if ($os) { $os.Caption } else { '' }
    }
}

function Get-LdaSettings {
    [CmdletBinding()]
    param([switch]$Reload)
    if ($Reload) { $script:LdaSettings = $null }
    if ($null -eq $script:LdaSettings) {
        $path = Join-Path (Get-LdaRoot) 'Config\settings.json'
        if (-not (Test-Path -LiteralPath $path)) {
            throw "Lda settings not found: $path"
        }
        $script:LdaSettings = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
    }
    return $script:LdaSettings
}

function Save-LdaSettings {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [psobject]$Settings
    )
    $path = Join-Path (Get-LdaRoot) 'Config\settings.json'
    $json = $Settings | ConvertTo-Json -Depth 20
    Set-Content -LiteralPath $path -Value $json -Encoding UTF8
    $script:LdaSettings = $Settings
    Write-LdaLog -Level INFO -Message 'Settings saved' -Category 'Core'
}

function Get-LdaStatePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$ExecutionId
    )
    $path = Join-Path (Get-LdaRoot) "State\executions\$ExecutionId"
    if (-not (Test-Path -LiteralPath $path)) {
        New-Item -ItemType Directory -Path $path -Force | Out-Null
    }
    return $path
}

function Initialize-LdaEnvironment {
    [CmdletBinding()]
    param(
        [string]$RootPath,
        [switch]$Force
    )

    if ($RootPath) { Set-LdaRoot -Path $RootPath }
    if ($Force) {
        $script:LdaSettings = $null
        $script:LdaEnvReady = $false
    }

    $root = Get-LdaRoot
    $dirs = @(
        (Join-Path $root 'Logs'),
        (Join-Path $root 'Reports'),
        (Join-Path $root 'State'),
        (Join-Path $root 'State\executions'),
        (Join-Path $root 'Data'),
        (Join-Path $root 'Assets')
    )

    foreach ($d in $dirs) {
        if (-not (Test-Path -LiteralPath $d)) {
            New-Item -ItemType Directory -Path $d -Force | Out-Null
        }
    }

    $null = Get-LdaSettings

    $alreadyReady = $false
    try { if ($script:LdaEnvReady) { $alreadyReady = $true } } catch { $alreadyReady = $false }
    if (-not $alreadyReady) {
        Write-LdaLog -Level INFO -Message "Lda environment initialized (v$(Get-LdaVersion))" -Category 'Core'
        $script:LdaEnvReady = $true
    }

    return [ordered]@{
        root        = $root
        version     = Get-LdaVersion
        directories = $dirs
        os          = Get-LdaOSInfo
    }
}

Export-ModuleMember -Function @(
    'Get-LdaRoot',
    'Set-LdaRoot',
    'Get-LdaStatePath',
    'Get-LdaVersion',
    'New-LdaExecutionId',
    'Write-LdaLog',
    'Test-LdaAdmin',
    'Get-LdaOSInfo',
    'Get-LdaSettings',
    'Save-LdaSettings',
    'Initialize-LdaEnvironment'
)