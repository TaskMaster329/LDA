# LDA

**Windows Event Generation & Validation Framework**

Практический инструмент для SOC/SIEM: выбор Windows Event ID, генерация реальных системных действий, проверка появления записи в Event Log и безопасный откат временных изменений.

> Краткая инструкция: **[USAGE.md](USAGE.md)**  
> Репозиторий: https://github.com/TaskMaster329/LDA  
> Релизы (архивы `LDA-x.y.z.zip`): https://github.com/TaskMaster329/LDA/releases

## Назначение

- Генерация Windows-событий по каталогу Event ID (без подделки Security log).
- Проверка фактического появления события (`Get-WinEvent`).
- Управление Audit Policy со снимком и восстановлением.
- Rollback временных объектов (`LDA_*`).
- Recovery незавершённых Execution ID после сбоя/перезагрузки.
- Экспорт клиентской задачи: один `.ps1` по выбранным событиям (архив целиком не нужен).
- Отчёты JSON / CSV / TXT.

## Поддерживаемые ОС

- Windows 11
- Windows Server 2025 (и совместимые Windows Server 2019/2022)

## Требования

- PowerShell **7.4+** (рекомендуется) или Windows PowerShell **5.1+**
- Права **Administrator** для большинства Security/SCM/Firewall сценариев
- WPF (встроено в Windows desktop/server with Desktop Experience)

## Установка

1. Скопируйте каталог `LDA` на целевой хост.
2. (Опционально) Установите PowerShell 7: `winget install Microsoft.PowerShell`
3. Для MSI-событий положите тестовый пакет в `Assets\LDATest.msi` (см. `Assets\README_MSI.txt`).

## Запуск

```powershell
cd C:\Path\To\LDA
powershell.exe -STA -ExecutionPolicy Bypass -File .\LDA.ps1
```

Или:

```powershell
pwsh -STA -File .\LDA.ps1
```

Параметры:

- `-NoElevate` — не запрашивать UAC elevation
- `-NoRecoveryPrompt` — не предлагать recovery при старте
- `-ExportTask -CatalogKeys 'Provider:Id',... -OutputPath .\client.ps1` — собрать задачу для клиента

## Экспорт задачи для клиента

В GUI: **Каталог / Выполнение → «Экспорт задачи (.ps1)»**.

Или CLI:

```powershell
.\LDA.ps1 -NoElevate -ExportTask `
  -CatalogKeys 'Microsoft-Windows-Security-Auditing:4688','Microsoft-Windows-Security-Auditing:4720' `
  -OutputPath .\Exports\LDA-Task-demo.ps1
```

Клиенту передаётся один скрипт: он сам распакует runtime, сгенерирует выбранные события и выполнит откат временных объектов.

## Использование GUI

Разделы (русский интерфейс):

1. **Dashboard** — сводка статусов и прогресс
2. **Каталог** — поиск/фильтры, выбор Event ID, экспорт задачи
3. **Детали** — Provider, Channel, audit, ограничения, откат
4. **Выполнение** — запуск выбранных/видимых, экспорт задачи, отмена, результаты
5. **Настройки** — таймауты verifier, rollback, Domain Mode, updates
6. **Отчёты** — история `Reports\`

Перед необратимыми/reboot-сценариями отметьте подтверждение. Для AD — отдельное согласие.

## Режимы

### MIXED (по умолчанию)

- **Native Generation** — реальные действия Windows (учётки, задачи, службы, firewall, процессы и т.д.)
- **Test Generation** — контролируемые тестовые механизмы без подделки системных Event ID

Прямая запись фальшивых Security-событий **запрещена**.

### Local Mode / Domain Mode

- Local: локальные УЗ/группы/службы/задачи
- Domain: только при `domain.enabled=true`, заполненном `testOuDn` и явном согласии в GUI

## Event ID

Полный каталог: `Config\events.json`  
Матрица покрытия: [EVENT_COVERAGE.md](EVENT_COVERAGE.md)

Ключ события: `Provider:EventId`.

## Rollback Manager

Любое создание временного объекта регистрируется в `State\executions\<ExecutionId>\rollback.json`.

После генерации (успех/ошибка) выполняется LIFO-откат. Удаляются только объекты с маркером текущего Execution ID и префиксом `LDA_`.

## Audit Manager

Перед Security-сценариями:

1. Снимок `auditpol`
2. Включение нужных подкатегорий
3. Генерация
4. Восстановление исходных значений с детектированием конфликтов

## Отчёты

Папка `Reports\<yyyyMMdd_HHmmss>\`:

- `report.json` — подробный
- `report.csv` — плоская таблица
- `report.txt` — читаемый отчёт на русском

## Обновления

В Settings → «Проверить обновления».

Если `updates.updateUrl` пуст или нет проверяемого SHA256 — автоустановка **не выполняется**.

## Типовые ошибки

| Симптом | Причина | Действие |
|---|---|---|
| TIMEOUT | Audit policy выключена / нет прав | Запуск от Admin, проверить auditpol |
| NOT_AVAILABLE | Нет Sysmon / канала | Установить компонент или сменить статус |
| DOMAIN_REQUIRED | Нужен AD | Domain Mode + OU + согласие |
| MSI_MISSING | Нет тестового MSI | Добавить `Assets\LDATest.msi` |
| Access denied на auditpol | Нет SeSecurityPrivilege | Elevated shell |

## Известные ограничения

- Event 41 / 6008 / 4949 не генерируются намеренно (безопасность).
- RDP/Kerberos/CAP часто требуют ручных или доменных условий.
- PowerShell 5.1 поддерживается, но целевой стек — 7.4+.
- Генерация не имитирует аварийное отключение питания.

## Структура

См. каталоги `Modules\`, `GUI\`, `Config\`, `Tests\`, `State\`, `Reports\`, `Logs\`.

## Лицензия

MIT — файл `LICENSE`.
