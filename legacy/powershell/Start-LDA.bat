@echo off
cd /d "%~dp0"
echo Closing previous LDA windows...
taskkill /FI "WINDOWTITLE eq LDA*" /F >nul 2>&1
taskkill /FI "WINDOWTITLE eq Lda*" /F >nul 2>&1
echo Starting LDA...
powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0LDA.ps1"
