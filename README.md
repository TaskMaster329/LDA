# LDA

**Windows Event Generation & Validation Framework** (native .NET 8)

Репозиторий: https://github.com/TaskMaster329/LDA  
Релизы: https://github.com/TaskMaster329/LDA/releases  

Краткая инструкция: [docs/USAGE.md](docs/USAGE.md)

## Что это

SOC/SIEM-лабораторный инструмент: выбираете Windows Event ID → LDA выполняет реальные системные действия → проверяет появление записи в Event Log → откатывает временные объекты.

## Стек (ветка feature/lda-native)

| Компонент | Технология |
|---|---|
| Движок | C# / .NET 8 (`Lda.Core`, `Lda.Generators`) |
| GUI | WPF (`Lda.App` → `LDA.exe`) |
| CLI | `lda.exe` (`run`, `export-task`, `list`) |
| Клиентская задача | тонкий PowerShell self-extract + native payload |
| Legacy | `legacy/powershell/` (прежний PS runtime) |

## Быстрый старт (из исходников)

```powershell
# Требуется .NET 8 SDK
dotnet build LDA.sln -c Release
dotnet test src\Lda.Tests\Lda.Tests.csproj -c Release
.\build\Publish-LDA.ps1
```

Запуск GUI из publish: `publish\app\LDA.exe`  
CLI: `publish\cli\lda.exe list`

## Экспорт задачи клиенту

В GUI: **Экспорт задачи (.ps1)**  
или:

```powershell
publish\cli\lda.exe export-task --keys Microsoft-Windows-Security-Auditing:4688 --output Exports\task.ps1
```

## Структура

```
src/           — .NET solution
catalog/       — events.json (источник правды)
legacy/        — PowerShell fallback
build/         — Publish-LDA.ps1
docs/          — USAGE
Releases/      — LDA-x.y.z.zip
```

## Безопасность

- Не генерирует запрещённые IRREVERSIBLE (unexpected shutdown, firewall reset)
- MANUAL/UNSUPPORTED остаются честными (без ложного SUCCESS)
- Запускайте на лабораторных хостах по согласованной процедуре

## Лицензия

MIT — `LICENSE`
