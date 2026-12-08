# Legacy PowerShell runtime

Сохранённый runtime LDA до native-порта (ветка `feature/lda-native`).

Запуск (fallback):

```powershell
cd legacy\powershell
powershell.exe -STA -ExecutionPolicy Bypass -File .\LDA.ps1
```

Основной путь — `LDA.exe` / `cli\lda.exe` из релизного архива или `publish\`.
