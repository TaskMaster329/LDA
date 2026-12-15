#Requires -Version 5.1
<#
.SYNOPSIS
  Publish LDA native apps and create Releases/LDA-<version>.zip
#>
[CmdletBinding()]
param(
    [string]$Configuration = 'Release',
    [switch]$SkipTests
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $Root
$dotnet = Join-Path ${env:ProgramFiles} 'dotnet\dotnet.exe'
if (-not (Test-Path $dotnet)) { $dotnet = 'dotnet' }

$version = (Get-Content (Join-Path $Root 'VERSION') -Raw).Trim()
Write-Host "=== LDA Publish $version ===" -ForegroundColor Cyan

if (-not $SkipTests) {
    & $dotnet test (Join-Path $Root 'src\Lda.Tests\Lda.Tests.csproj') -c $Configuration
    if ($LASTEXITCODE -ne 0) { throw 'Tests failed' }
}

$pubCli = Join-Path $Root 'publish\cli'
$pubApp = Join-Path $Root 'publish\app'
$pubSvc = Join-Path $Root 'publish\svc'
Remove-Item $pubCli, $pubApp, $pubSvc -Recurse -Force -ErrorAction SilentlyContinue

$single = @('-p:PublishSingleFile=true', '-p:IncludeNativeLibrariesForSelfExtract=true', '-p:EnableCompressionInSingleFile=true')
& $dotnet publish (Join-Path $Root 'src\Lda.Svc\Lda.Svc.csproj') -c $Configuration -o $pubSvc --self-contained true -r win-x64
if ($LASTEXITCODE -ne 0) { throw 'Service publish failed' }
& $dotnet publish (Join-Path $Root 'src\Lda.Cli\Lda.Cli.csproj') -c $Configuration -o $pubCli --self-contained true -r win-x64 @single
if ($LASTEXITCODE -ne 0) { throw 'CLI publish failed' }
& $dotnet publish (Join-Path $Root 'src\Lda.App\Lda.App.csproj') -c $Configuration -o $pubApp --self-contained true -r win-x64 @single
if ($LASTEXITCODE -ne 0) { throw 'App publish failed' }
Copy-Item $pubSvc (Join-Path $pubApp 'svc') -Recurse -Force
Copy-Item $pubSvc (Join-Path $pubCli 'svc') -Recurse -Force

# Stage package
$stage = Join-Path $env:TEMP ("lda_pub_" + [guid]::NewGuid().ToString('N'))
$payload = Join-Path $stage "LDA-$version"
New-Item -ItemType Directory -Path $payload -Force | Out-Null
Copy-Item $pubApp\* $payload -Recurse -Force
New-Item -ItemType Directory -Path (Join-Path $payload 'cli') -Force | Out-Null
Copy-Item $pubCli\* (Join-Path $payload 'cli') -Recurse -Force
Copy-Item (Join-Path $Root 'catalog') (Join-Path $payload 'catalog') -Recurse -Force
Copy-Item (Join-Path $Root 'VERSION') (Join-Path $payload 'VERSION') -Force
Copy-Item (Join-Path $Root 'docs') (Join-Path $payload 'docs') -Recurse -Force -ErrorAction SilentlyContinue
Copy-Item (Join-Path $Root 'README.md') (Join-Path $payload 'README.md') -Force -ErrorAction SilentlyContinue
Copy-Item (Join-Path $Root 'LICENSE') (Join-Path $payload 'LICENSE') -Force -ErrorAction SilentlyContinue

# Launcher
@"
@echo off
cd /d "%~dp0"
start "" "%~dp0LDA.exe"
"@ | Set-Content -Path (Join-Path $payload 'Start-LDA.bat') -Encoding ASCII

$releases = Join-Path $Root 'Releases'
New-Item -ItemType Directory -Path $releases -Force | Out-Null
$zip = Join-Path $releases "LDA-$version.zip"
if (Test-Path $zip) { Remove-Item $zip -Force }
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::CreateFromDirectory($stage, $zip)
$hash = (Get-FileHash $zip -Algorithm SHA256).Hash
Set-Content -Path "$zip.sha256" -Value "$hash  LDA-$version.zip" -Encoding ASCII
Remove-Item $stage -Recurse -Force

Write-Host "Package: $zip"
Write-Host "SHA256 : $hash"
[pscustomobject]@{ Version = $version; ZipPath = $zip; Sha256 = $hash }
