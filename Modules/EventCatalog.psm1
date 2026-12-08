#Requires -Version 5.1
Set-StrictMode -Version Latest

$script:CatalogCache = $null
$script:CategoryCache = $null

$script:ClassicProviders = @(
    'User32',
    'EventLog',
    'Service Control Manager',
    'MsiInstaller',
    'Application',
    'Application Error',
    'Application Hang',
    'Windows Error Reporting',
    '.NET Runtime',
    'ESENT',
    'SideBySide',
    'VSS',
    'Software Protection Platform Service',
    'Microsoft-Windows-RestartManager',
    'Microsoft-Windows-Application-Experience'
)

function ConvertTo-LdaCatalogItem {
    param($e)
    $status = [string]$e.supportStatus
    $statusRu = switch ($status) {
        'SUPPORTED'   { 'Можно запускать' }
        'CONDITIONAL' { 'Нужны условия' }
        'MANUAL'      { 'Только вручную' }
        'UNSUPPORTED' { 'Запрещено' }
        default       { $status }
    }
    $channelShort = [string]$e.channel
    if ($channelShort -eq 'Microsoft-Windows-Sysmon/Operational') { $channelShort = 'Sysmon' }
    elseif ($channelShort -like 'Microsoft-Windows-TerminalServices*') { $channelShort = 'RDP' }

    return [pscustomobject]@{
        CatalogKey           = [string]$e.catalogKey
        EventId              = [int]$e.eventId
        Name                 = [string]$e.name
        NameRu               = [string]$e.nameRu
        Provider             = [string]$e.provider
        Channel              = [string]$e.channel
        ChannelShort         = $channelShort
        Category             = [string]$e.category
        Description          = [string]$e.description
        Requirements         = @($e.requirements)
        AuditPolicy          = @($e.auditPolicy)
        Privileges           = @($e.privileges)
        GenerationMethod     = [string]$e.generationMethod
        SupportStatus        = $status
        SupportStatusRu      = $statusRu
        Rollback             = [string]$e.rollback
        ComponentDependency  = $(if ($e.componentDependency) { [string]$e.componentDependency } else { $null })
        Limitations          = [string]$e.limitations
        PlannedActions       = [string]$e.plannedActions
        RequiresConfirmation = [bool]$e.requiresConfirmation
        Generator            = [string]$e.generator
        Selected             = $false
        RuntimeStatus        = 'PENDING'
        AvailabilityNote     = ''
    }
}

function Get-LdaEventCatalog {
    [CmdletBinding()]
    param([switch]$Reload)
    if ($script:CatalogCache -and -not $Reload) { return $script:CatalogCache }

    $root = Get-LdaRoot
    $files = @(
        (Join-Path $root 'Config\events.json'),
        (Join-Path $root 'Config\events-extra.json')
    )
    $seen = @{}
    $list = @()
    foreach ($path in $files) {
        if (-not (Test-Path -LiteralPath $path)) { continue }
        $raw = Get-Content -Path $path -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($e in @($raw.events)) {
            $key = [string]$e.catalogKey
            if (-not $key -or $seen.ContainsKey($key)) { continue }
            $seen[$key] = $true
            $list += ConvertTo-LdaCatalogItem -e $e
        }
    }
    $script:CatalogCache = $list
    return $script:CatalogCache
}

function Get-LdaEventCategories {
    if ($script:CategoryCache) { return $script:CategoryCache }
    $path = Join-Path (Get-LdaRoot) 'Config\categories.json'
    $raw = Get-Content -Path $path -Raw -Encoding UTF8 | ConvertFrom-Json
    $script:CategoryCache = @($raw.categories)
    return $script:CategoryCache
}

function Get-LdaEvent {
    [CmdletBinding()]
    param(
        [string]$CatalogKey,
        [int]$EventId,
        [string]$Provider
    )
    $all = Get-LdaEventCatalog
    if ($CatalogKey) {
        return $all | Where-Object { $_.CatalogKey -eq $CatalogKey } | Select-Object -First 1
    }
    if ($PSBoundParameters.ContainsKey('EventId') -and $Provider) {
        return $all | Where-Object { $_.EventId -eq $EventId -and $_.Provider -eq $Provider } | Select-Object -First 1
    }
    if ($PSBoundParameters.ContainsKey('EventId')) {
        $matches = @($all | Where-Object { $_.EventId -eq $EventId })
        if ($matches.Count -gt 1) {
            Write-LdaLog -Level WARN -Message "EventId $EventId имеет несколько Provider. Укажите CatalogKey или Provider."
        }
        return $matches | Select-Object -First 1
    }
    return $null
}

function Search-LdaEvent {
    [CmdletBinding()]
    param(
        [string]$EventIdQuery,
        [string]$NameQuery,
        [string]$Provider,
        [string]$Channel,
        [string]$Category,
        [string]$SupportStatus
    )
    $items = Get-LdaEventCatalog
    if ($EventIdQuery) {
        $items = $items | Where-Object { $_.EventId.ToString() -like "*$EventIdQuery*" }
    }
    if ($NameQuery) {
        $q = $NameQuery.ToLowerInvariant()
        $items = $items | Where-Object {
            $_.Name.ToLowerInvariant().Contains($q) -or $_.NameRu.ToLowerInvariant().Contains($q)
        }
    }
    if ($Provider) { $items = $items | Where-Object { $_.Provider -eq $Provider } }
    if ($Channel) { $items = $items | Where-Object { $_.Channel -eq $Channel } }
    if ($Category) { $items = $items | Where-Object { $_.Category -eq $Category } }
    if ($SupportStatus) { $items = $items | Where-Object { $_.SupportStatus -eq $SupportStatus } }
    return @($items)
}

function Test-LdaProviderPresent {
    param([Parameter(Mandatory)][string]$Provider)
    if ($script:ClassicProviders -contains $Provider) { return $true }
    try {
        $null = Get-WinEvent -ListProvider $Provider -ErrorAction Stop
        return $true
    }
    catch {
        return $false
    }
}

function Test-LdaChannelPresent {
    param([Parameter(Mandatory)][string]$Channel)
    try {
        $log = Get-WinEvent -ListLog $Channel -ErrorAction Stop
        return [bool]$log
    }
    catch {
        # Some operational channels may need wevtutil
        try {
            $out = & wevtutil gl $Channel 2>$null
            return ($LASTEXITCODE -eq 0 -and $out)
        }
        catch { return $false }
    }
}

function Test-LdaComponentPresent {
    param([string]$Component)
    if (-not $Component) { return $true }
    switch ($Component) {
        'Sysmon' {
            if (Test-LdaProviderPresent -Provider 'Microsoft-Windows-Sysmon') { return $true }
            $svc = Get-Service -Name 'Sysmon*','sysmon*' -ErrorAction SilentlyContinue | Select-Object -First 1
            return [bool]$svc
        }
        'MsiInstaller' { return (Test-Path "$env:SystemRoot\System32\msiexec.exe") }
        'ADDS' {
            $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
            return [bool]($cs -and $cs.PartOfDomain)
        }
        'RDP' {
            $svc = Get-Service -Name TermService -ErrorAction SilentlyContinue
            return ($svc -and $svc.Status -eq 'Running')
        }
        default { return $true }
    }
}

function Test-LdaEventAvailability {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Event,
        [switch]$UpdateObject
    )
    $notes = @()
    $status = [string]$Event.SupportStatus

    if (-not (Test-LdaProviderPresent -Provider $Event.Provider)) {
        $notes += "Provider '$($Event.Provider)' недоступен"
        $status = 'NOT_AVAILABLE'
    }
    if (-not (Test-LdaChannelPresent -Channel $Event.Channel)) {
        $notes += "Channel '$($Event.Channel)' недоступен"
        if ($status -ne 'NOT_AVAILABLE') { $status = 'NOT_AVAILABLE' }
    }
    if ($Event.ComponentDependency -and -not (Test-LdaComponentPresent -Component $Event.ComponentDependency)) {
        $notes += "Компонент '$($Event.ComponentDependency)' отсутствует"
        $status = 'NOT_AVAILABLE'
    }

    # Promote only Sysmon IDs that typically fire with default/common configs
    $sysmonReliable = @(1, 5, 7, 11, 12, 13, 17, 18)
    if ($status -eq 'CONDITIONAL' -and $Event.ComponentDependency -eq 'Sysmon' -and (Test-LdaComponentPresent -Component 'Sysmon')) {
        if ($sysmonReliable -contains [int]$Event.EventId) {
            $status = 'SUPPORTED'
            $notes = @('Sysmon обнаружен — автопроверка доступна')
        }
        else {
            $notes += 'Sysmon установлен, но событие зависит от правил в sysmonconfig (может быть TIMEOUT)'
        }
    }

    $result = [pscustomobject]@{
        CatalogKey    = $Event.CatalogKey
        Available     = ($status -ne 'NOT_AVAILABLE')
        SupportStatus = $status
        Notes         = ($notes -join '; ')
    }
    if ($UpdateObject) {
        $Event.SupportStatus = $status
        $Event.AvailabilityNote = $result.Notes
        if ($Event.PSObject.Properties['SupportStatusRu']) {
            $Event.SupportStatusRu = switch ($status) {
                'SUPPORTED'    { 'Можно запускать' }
                'CONDITIONAL'  { 'Нужны условия' }
                'MANUAL'       { 'Только вручную' }
                'UNSUPPORTED'  { 'Запрещено' }
                'NOT_AVAILABLE'{ 'Недоступно' }
                default        { $status }
            }
        }
    }
    return $result
}

function Update-LdaCatalogAvailability {
    $all = Get-LdaEventCatalog
    foreach ($e in $all) {
        $null = Test-LdaEventAvailability -Event $e -UpdateObject
    }
    return $all
}

Export-ModuleMember -Function @(
    'Get-LdaEventCatalog',
    'Get-LdaEventCategories',
    'Get-LdaEvent',
    'Search-LdaEvent',
    'Test-LdaProviderPresent',
    'Test-LdaChannelPresent',
    'Test-LdaComponentPresent',
    'Test-LdaEventAvailability',
    'Update-LdaCatalogAvailability'
)
