# LDA Native — как работать

## Требования

- Windows 10/11 или Windows Server 2019+
- Релизный `LDA.exe` / `lda.exe` самодостаточные (отдельный runtime не нужен). Рядом лежит `svc\Lda.Svc.exe` для события 7036.
- Права Administrator для Security/SCM/Firewall сценариев

## Запуск GUI

Из релизного архива `LDA-1.4.10.zip`:

```bat
Start-LDA.bat
```

или `LDA.exe`.

1. Отметьте события в каталоге
2. **Запустить выбранные** — генерация, проверка журнала, откат
3. **Экспорт задачи (.ps1)** — один скрипт для клиента

## CLI

```bat
cli\lda.exe list
cli\lda.exe run --keys Microsoft-Windows-Security-Auditing:4688 Microsoft-Windows-Security-Auditing:4720 --confirm
cli\lda.exe export-task --keys Microsoft-Windows-Security-Auditing:4688 --output Exports\task.ps1
```

## Клиентская задача

Клиенту передаётся только `.ps1` (self-extracting). Внутри — native `lda.exe` + урезанный каталог. Откат выполняется тем же `Lda.Core`.

```powershell
powershell.exe -ExecutionPolicy Bypass -File .\LDA-Task-client.ps1
```

## Сборка релиза

```powershell
.\build\Publish-LDA.ps1
```

Артефакт: `Releases\LDA-<version>.zip` + `.sha256`. В архиве только EXE: `LDA.exe`, `cli\lda.exe` и `svc\Lda.Svc.exe`.
