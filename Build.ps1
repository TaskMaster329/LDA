#Requires -Version 5.1
<#
.SYNOPSIS
  Сборка релизного пакета LDA (валидация + ZIP).
#>
[CmdletBinding()]
param(
    [string]$OutputDir,
    [switch]$SkipTests
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $Root

if (-not $OutputDir) {
    $OutputDir = Join-Path $Root 'Releases'
}

$version = (Get-Content (Join-Path $Root 'VERSION') -Raw).Trim()
$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$packageName = "LDA-$version"
$stage = Join-Path $env:TEMP "lda_build_$stamp"
$zipPath = Join-Path $OutputDir "$packageName.zip"

Write-Host "=== LDA Build $version ===" -ForegroundColor Cyan

# 1) Syntax check
Write-Host "[1/4] Syntax check..."
$files = Get-ChildItem $Root -Recurse -Include *.ps1, *.psm1 |
    Where-Object { $_.FullName -notmatch '\\(Logs|Reports|State|dist)\\' -and $_.Name -ne 'Build.ps1' }
foreach ($f in $files) {
    $tokens = $null
    $errs = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errs)
    if ($errs) {
        throw "Parse error in $($f.FullName): $($errs[0].Message)"
    }
}
Write-Host "  OK: $($files.Count) files"

# 2) XAML
Write-Host "[2/4] XAML load..."
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml
[xml]$xaml = Get-Content (Join-Path $Root 'GUI\MainWindow.xaml') -Raw -Encoding UTF8
$window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
if (-not $window) { throw 'XAML load failed' }
$window.Close()
Write-Host '  OK'

# 3) Tests
if (-not $SkipTests) {
    Write-Host '[3/4] Tests...'
    foreach ($t in @(
            'Test-Core.ps1',
            'Test-EventCatalog.ps1',
            'Test-EventVerifier.ps1',
            'Test-Rollback.ps1',
            'Test-Reports.ps1',
            'Test-Generators.ps1'
        )) {
        $path = Join-Path $Root "Tests\$t"
        Write-Host "  -> $t"
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $path
        if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) {
            throw "Test failed: $t"
        }
    }
    Write-Host '  OK'
}
else {
    Write-Host '[3/4] Tests skipped'
}

# 4) Package
Write-Host '[4/4] Packaging...'
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory -Path $stage -Force | Out-Null
$payload = Join-Path $stage $packageName
New-Item -ItemType Directory -Path $payload -Force | Out-Null

$include = @(
    'LDA.ps1',
    'Start-LDA.bat',
    'README.md',
    'EVENT_COVERAGE.md',
    'LICENSE',
    'VERSION',
    'Build.ps1',
    '.gitignore',
    'Modules',
    'GUI',
    'Config',
    'Data',
    'Assets',
    'Tests'
)

foreach ($item in $include) {
    $src = Join-Path $Root $item
    if (Test-Path $src) {
        Copy-Item -Path $src -Destination (Join-Path $payload $item) -Recurse -Force
    }
}

# Empty runtime dirs
foreach ($d in @('Logs', 'Reports', 'State\executions')) {
    $dir = Join-Path $payload $d
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    Set-Content -Path (Join-Path $dir '.gitkeep') -Value '' -Encoding UTF8
}

# Remove local probe noise from Data if desired — keep research artifacts for transparency
# Strip accidental logs inside copied tree
Get-ChildItem $payload -Recurse -Include *.log -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue

if (-not (Test-Path $OutputDir)) {
    New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
}
# Keep legacy dist\ in sync for local convenience
$legacyDist = Join-Path $Root 'dist'
if (-not (Test-Path $legacyDist)) {
    New-Item -ItemType Directory -Path $legacyDist -Force | Out-Null
}
if (Test-Path $zipPath) { Remove-Item $zipPath -Force }

Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::CreateFromDirectory($stage, $zipPath, [System.IO.Compression.CompressionLevel]::Optimal, $false)

# SHA256
$hash = (Get-FileHash -Path $zipPath -Algorithm SHA256).Hash
$hashPath = "$zipPath.sha256"
Set-Content -Path $hashPath -Value "$hash  $(Split-Path $zipPath -Leaf)" -Encoding ASCII

# Mirror into dist\
Copy-Item -LiteralPath $zipPath -Destination (Join-Path $legacyDist (Split-Path $zipPath -Leaf)) -Force
Copy-Item -LiteralPath $hashPath -Destination (Join-Path $legacyDist (Split-Path $hashPath -Leaf)) -Force

Remove-Item $stage -Recurse -Force

$sizeMb = [math]::Round((Get-Item $zipPath).Length / 1MB, 2)
Write-Host ''
Write-Host "Build complete." -ForegroundColor Green
Write-Host "  Package : $zipPath"
Write-Host "  Size    : $sizeMb MB"
Write-Host "  SHA256  : $hash"
Write-Host "  HashFile: $hashPath"
Write-Host ''
Write-Host 'Запуск из распакованного пакета:'
Write-Host '  powershell.exe -STA -ExecutionPolicy Bypass -File .\LDA.ps1'
Write-Host ''
Write-Host 'GitHub Release (пример):'
Write-Host ("  gh release create v{0} `"{1}`" `"{2}`" --title `"LDA {0}`" --notes-file RELEASE_NOTES.md" -f $version, $zipPath, $hashPath)

[pscustomobject]@{
    Version  = $version
    ZipPath  = $zipPath
    Sha256   = $hash
    SizeMB   = $sizeMb
}
