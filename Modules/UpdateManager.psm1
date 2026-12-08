#Requires -Version 5.1
Set-StrictMode -Version Latest

function Compare-LdaVersion {
    param([string]$Current, [string]$Remote)
    try {
        $c = [version]($Current -replace '[^0-9.]', '')
        $r = [version]($Remote -replace '[^0-9.]', '')
        return $c.CompareTo($r)
    }
    catch { return 0 }
}

function Get-LdaUpdateInfo {
    [CmdletBinding()]
    param()
    $settings = Get-LdaSettings
    $current = Get-LdaVersion
    $url = [string]$settings.updates.updateUrl
    if (-not $url) {
        return [pscustomobject]@{
            CurrentVersion = $current
            UpdateAvailable = $false
            RemoteVersion = $null
            Notes = 'Источник обновлений не настроен (updates.updateUrl пуст). Автоустановка отключена.'
            CanInstall = $false
            ReleaseUrl = $null
            AssetUrl = $null
            ExpectedSha256 = $null
        }
    }
    try {
        $resp = Invoke-RestMethod -Uri $url -Method Get -ErrorAction Stop
        $remoteVer = $null
        $notes = $null
        $assetUrl = $null
        $sha = $null
        if ($resp.tag_name) {
            $remoteVer = ($resp.tag_name -replace '^v', '')
            $notes = [string]$resp.body
            $asset = @($resp.assets) | Where-Object { $_.name -match 'lda|\.zip$' } | Select-Object -First 1
            if ($asset) { $assetUrl = $asset.browser_download_url }
        }
        elseif ($resp.version) {
            $remoteVer = [string]$resp.version
            $notes = [string]$resp.changelog
            $assetUrl = [string]$resp.downloadUrl
            $sha = [string]$resp.sha256
        }
        $cmp = Compare-LdaVersion -Current $current -Remote $remoteVer
        $available = ($cmp -lt 0)
        # Without trusted signature / hash source, refuse auto-install
        $canInstall = $available -and $assetUrl -and $sha -and -not [string]::IsNullOrWhiteSpace($sha)
        return [pscustomobject]@{
            CurrentVersion  = $current
            UpdateAvailable = $available
            RemoteVersion   = $remoteVer
            Notes           = $notes
            CanInstall      = $canInstall
            ReleaseUrl      = $url
            AssetUrl        = $assetUrl
            ExpectedSha256  = $sha
            Message         = $(if (-not $canInstall -and $available) { 'Обновление найдено, но нет проверяемой подписи/хеша — автоустановка запрещена.' } else { $null })
        }
    }
    catch {
        return [pscustomobject]@{
            CurrentVersion = $current
            UpdateAvailable = $false
            RemoteVersion = $null
            Notes = $_.Exception.Message
            CanInstall = $false
            ReleaseUrl = $url
            AssetUrl = $null
            ExpectedSha256 = $null
        }
    }
}

function Backup-LdaInstall {
    $root = Get-LdaRoot
    $backupRoot = Join-Path $root 'State\backups'
    if (-not (Test-Path $backupRoot)) { New-Item -ItemType Directory -Path $backupRoot -Force | Out-Null }
    $name = "backup_{0:yyyyMMdd_HHmmss}" -f (Get-Date)
    $dest = Join-Path $backupRoot $name
    New-Item -ItemType Directory -Path $dest -Force | Out-Null
    foreach ($item in @('Modules', 'GUI', 'Config', 'Lda.ps1', 'VERSION', 'README.md')) {
        $src = Join-Path $root $item
        if (Test-Path $src) {
            Copy-Item -Path $src -Destination $dest -Recurse -Force
        }
    }
    return $dest
}

function Install-LdaUpdate {
    [CmdletBinding()]
    param(
        [switch]$ForceConfirm
    )
    if (-not $ForceConfirm) {
        throw 'Установка обновления требует явного подтверждения (-ForceConfirm).'
    }
    $info = Get-LdaUpdateInfo
    if (-not $info.CanInstall) {
        throw "Автоустановка невозможна: $($info.Message)$($info.Notes)"
    }
    $backup = Backup-LdaInstall
    $temp = Join-Path $env:TEMP ("lda_update_" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $temp -Force | Out-Null
    $zip = Join-Path $temp 'update.zip'
    try {
        Invoke-WebRequest -Uri $info.AssetUrl -OutFile $zip -UseBasicParsing -ErrorAction Stop
        $hash = (Get-FileHash -Path $zip -Algorithm SHA256).Hash
        if ($hash -ne $info.ExpectedSha256 -and $hash.ToLowerInvariant() -ne $info.ExpectedSha256.ToLowerInvariant()) {
            throw "Нарушена целостность пакета. Ожидался $($info.ExpectedSha256), получено $hash"
        }
        Expand-Archive -Path $zip -DestinationPath $temp -Force
        # Do not blindly overwrite without structure check
        $payload = Get-ChildItem $temp -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'Lda.ps1') } | Select-Object -First 1
        if (-not $payload) {
            if (Test-Path (Join-Path $temp 'Lda.ps1')) { $payload = Get-Item $temp }
        }
        if (-not $payload) { throw 'В архиве обновления не найден Lda.ps1' }
        $root = Get-LdaRoot
        Copy-Item -Path (Join-Path $payload.FullName '*') -Destination $root -Recurse -Force
        Write-LdaLog -Level INFO -Message "Обновление установлено с $($info.RemoteVersion). Backup=$backup"
        return [pscustomobject]@{ Success = $true; Backup = $backup; Version = $info.RemoteVersion }
    }
    catch {
        Write-LdaLog -Level ERROR -Message "Update failed: $($_.Exception.Message)"
        throw
    }
    finally {
        Remove-Item -Path $temp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Undo-LdaUpdate {
    param([Parameter(Mandatory)][string]$BackupPath)
    if (-not (Test-Path $BackupPath)) { throw "Backup не найден: $BackupPath" }
    $root = Get-LdaRoot
    Copy-Item -Path (Join-Path $BackupPath '*') -Destination $root -Recurse -Force
    Write-LdaLog -Level INFO -Message "Выполнен откат обновления из $BackupPath"
    return $true
}

Export-ModuleMember -Function @(
    'Compare-LdaVersion',
    'Get-LdaUpdateInfo',
    'Backup-LdaInstall',
    'Install-LdaUpdate',
    'Undo-LdaUpdate'
)
