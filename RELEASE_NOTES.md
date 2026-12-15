# LDA 1.4.1

- Запрос прав администратора при запуске `LDA.exe` и `lda.exe`
- Reboot и shutdown выполняются в конце очереди, после остальных событий
- Интерфейс: светлая корпоративная палитра, боковое меню, окно входа
- Вход в учётную запись не имитируется: поставщик авторизации пока не подключён, лаборатория открывается локально

# LDA 1.4.0 (native)

## Что нового

- Нативный движок **C# / .NET 8** + WPF GUI (`LDA.exe`)
- CLI `lda.exe`: `run`, `export-task`, `list`
- Экспорт клиентской задачи: self-extracting `.ps1` с native payload и откатом
- Платформа: каталог, batch (parallel ≤3), audit once-per-batch, verify по RecordId, отчёты JSON/CSV/TXT
- Релиз — самодостаточные `LDA.exe` и `lda.exe`, служба `svc\Lda.Svc.exe`
- MSI 1033, 11707, 11728, 1034 через собственный пакет LDA Lab
- PowerShell-runtime убран: продукт только EXE

## Установка

1. Скачайте `LDA-1.4.1.zip`
2. Распакуйте
3. Запустите `Start-LDA.bat` или `LDA.exe` от администратора

См. [docs/USAGE.md](docs/USAGE.md)
