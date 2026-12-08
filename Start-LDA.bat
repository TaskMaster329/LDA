@echo off
cd /d "%~dp0"
if exist "%~dp0publish\app\LDA.exe" (
  start "" "%~dp0publish\app\LDA.exe"
  exit /b 0
)
if exist "%~dp0src\Lda.App\bin\Release\net8.0-windows\win-x64\LDA.exe" (
  start "" "%~dp0src\Lda.App\bin\Release\net8.0-windows\win-x64\LDA.exe"
  exit /b 0
)
if exist "%~dp0src\Lda.App\bin\Release\net8.0-windows\LDA.exe" (
  start "" "%~dp0src\Lda.App\bin\Release\net8.0-windows\LDA.exe"
  exit /b 0
)
echo LDA.exe not found. Run: powershell -File .\build\Publish-LDA.ps1
pause
