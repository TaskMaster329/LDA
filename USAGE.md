# LDA — как работать

## 1. Оператор (полная установка)

1. Скачайте релизный архив `LDA-x.y.z.zip` с GitHub Releases.
2. Распакуйте в любую папку (например `C:\Tools\LDA`).
3. Запустите от администратора:

```powershell
cd C:\Tools\LDA
.\Start-LDA.bat
```

или:

```powershell
powershell.exe -STA -ExecutionPolicy Bypass -File .\LDA.ps1
```

4. В GUI:
   - **Каталог** — отметьте нужные Event ID
   - **Выполнение** — «Запустить выбранные»
   - дождитесь генерации, проверки журнала и **отката** временных объектов
5. Отчёты появятся в `Reports\`.

## 2. Задача для клиента (без полного архива)

Вместо передачи всего LDA клиенту отдайте один `.ps1`.

### Из GUI

1. Выберите события в каталоге.
2. Нажмите **«Экспорт задачи (.ps1)»**.
3. Сохраните файл и отправьте клиенту.

### Из CLI

```powershell
.\LDA.ps1 -NoElevate -ExportTask `
  -CatalogKeys 'Microsoft-Windows-Security-Auditing:4688','Microsoft-Windows-Security-Auditing:4720' `
  -OutputPath .\Exports\LDA-Task-client.ps1
```

### У клиента

```powershell
powershell.exe -ExecutionPolicy Bypass -File .\LDA-Task-client.ps1
```

Скрипт сам поднимет UAC (если нужно), распакует runtime во временную папку, сгенерирует события и выполнит откат.

Полезные ключи клиентского скрипта:

| Параметр | Смысл |
|---|---|
| `-KeepWorkDir` | не удалять рабочую папку в `%TEMP%` (для разбора) |
| `-SkipRollback` | не откатывать (только для диагностики) |
| `-ResultFile path.json` | куда сохранить итог |

## 3. Сборка нового релиза

На машине разработчика:

```powershell
cd C:\Path\To\LDA
.\Build.ps1
```

Результат:

- `Releases\LDA-<version>.zip`
- `Releases\LDA-<version>.zip.sha256`

Публикация на GitHub:

```powershell
gh release create v1.3.0 `
  .\Releases\LDA-1.3.0.zip `
  .\Releases\LDA-1.3.0.zip.sha256 `
  --title "LDA 1.3.0" `
  --notes-file .\RELEASE_NOTES.md
```

## 4. Правила безопасности

- Запускайте только на тестовых/лабораторных хостах или по согласованной процедуре.
- Security-события требуют Admin и корректный Advanced Audit.
- Необратимые сценарии (reboot и т.п.) — только с явным подтверждением в GUI.
- AD-операции — только при Domain Mode + OU + отдельном согласии.

## 5. Типовой сценарий SOC

1. Оператор выбирает набор Event ID под проверку SIEM-правил.
2. Экспортирует клиентскую задачу `.ps1`.
3. Клиент/инженер запускает скрипт на целевом Windows-хосте.
4. SIEM должен увидеть события; LDA откатывает временные УЗ/задачи/правила.
5. Отчёт/JSON результата возвращается оператору.
