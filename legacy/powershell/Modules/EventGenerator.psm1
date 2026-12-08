#Requires -Version 5.1
Set-StrictMode -Version Latest

$script:GeneratorRegistry = @{}

function Register-LdaGenerator {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$CatalogKey,
        [Parameter(Mandatory)][scriptblock]$Handler,
        [string]$Description,
        [string]$GeneratorName
    )
    $script:GeneratorRegistry[$CatalogKey] = [pscustomobject]@{
        CatalogKey  = $CatalogKey
        Handler     = $Handler
        Description = if ($Description) { $Description } else { $GeneratorName }
        GeneratorName = $GeneratorName
    }
}

function Get-LdaGenerator {
    param([string]$CatalogKey)
    if ($CatalogKey) { return $script:GeneratorRegistry[$CatalogKey] }
    return $script:GeneratorRegistry.Values
}

function Import-LdaGenerators {
    [CmdletBinding()]
    param([switch]$Force)

    if (-not $Force -and $script:GeneratorRegistry.Count -gt 0) {
        return @($script:GeneratorRegistry.Keys)
    }

    if ($Force) {
        $script:GeneratorRegistry = @{}
    }

    $dir = Join-Path $PSScriptRoot 'Generators'
    if (-not (Test-Path -LiteralPath $dir)) {
        return @()
    }

    $init = Join-Path $dir '_Init.ps1'
    if (Test-Path -LiteralPath $init) {
        . $init
    }

    Get-ChildItem -LiteralPath $dir -Filter '*.ps1' -File |
        Where-Object { $_.Name -ne '_Init.ps1' } |
        Sort-Object Name |
        ForEach-Object {
            try {
                . $_.FullName
                if (Get-Command Write-LdaLog -ErrorAction SilentlyContinue) {
                    Write-LdaLog -Level DEBUG -Message "Loaded generator script $($_.Name)" -Category 'EventGenerator'
                }
            }
            catch {
                if (Get-Command Write-LdaLog -ErrorAction SilentlyContinue) {
                    Write-LdaLog -Level ERROR -Message "Failed to load $($_.Name): $($_.Exception.Message)" -Category 'EventGenerator'
                }
                else {
                    Write-Warning "Failed to load $($_.Name): $($_.Exception.Message)"
                }
            }
        }

    if (Get-Command Write-LdaLog -ErrorAction SilentlyContinue) {
        Write-LdaLog -Level INFO -Message "Registered generators: $($script:GeneratorRegistry.Count)" -Category 'EventGenerator'
    }

    return @($script:GeneratorRegistry.Keys)
}

function Test-LdaEventRequirements {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Event)
    $issues = @()
    if (-not (Test-LdaAdmin)) { $issues += 'Требуются права администратора' }
    $avail = Test-LdaEventAvailability -Event $Event
    if (-not $avail.Available) { $issues += $avail.Notes }
    if ($Event.SupportStatus -eq 'UNSUPPORTED') { $issues += 'Событие помечено как UNSUPPORTED' }
    if ($Event.ComponentDependency -eq 'ADDS' -and -not (Test-LdaDomainJoin)) {
        $issues += 'Требуется Domain Mode'
    }
    return [pscustomobject]@{
        Ok     = ($issues.Count -eq 0 -or ($Event.SupportStatus -in @('CONDITIONAL', 'MANUAL') -and $avail.Available))
        Issues = $issues
        Availability = $avail
    }
}

function Invoke-LdaEvent {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Event,
        [Parameter(Mandatory)][hashtable]$Context
    )
    $key = $Event.CatalogKey
    $gen = Get-LdaGenerator -CatalogKey $key
    if (-not $gen) {
        return @{
            Success = $false
            Status  = 'SKIPPED'
            Message = "Генератор для $key не зарегистрирован"
            Error   = "No generator"
        }
    }
    try {
        $result = & $gen.Handler $Context
        if (-not $result) {
            return @{ Success = $false; Status = 'FAILED'; Message = 'Пустой результат генератора'; Error = 'Empty' }
        }
        if ($result -is [hashtable]) { return $result }
        # PSCustomObject -> hashtable-like
        return @{
            Success = [bool]$result.Success
            Status  = $(if ($result.Status) { $result.Status } elseif ($result.Success) { 'GENERATED' } else { 'FAILED' })
            Message = [string]$result.Message
            Error   = [string]$result.Error
            Marker  = [string]$result.Marker
        }
    }
    catch {
        return @{
            Success = $false
            Status  = 'FAILED'
            Message = $_.Exception.Message
            Error   = $_.Exception.Message
        }
    }
}

Export-ModuleMember -Function @(
    'Register-LdaGenerator',
    'Get-LdaGenerator',
    'Import-LdaGenerators',
    'Test-LdaEventRequirements',
    'Invoke-LdaEvent'
)
