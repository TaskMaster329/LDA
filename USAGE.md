# LDA — как работать

Продукт — самодостаточные `LDA.exe` (окно) и `lda.exe` (командная строка). Отдельный .NET runtime не нужен.

## 1. Оператор

1. Скачайте `LDA-x.y.z.zip` с [GitHub Releases](https://github.com/TaskMaster329/LDA/releases).
2. Распакуйте в любую папку.
3. Запустите от администратора `Start-LDA.bat` или `LDA.exe`.
4. В каталоге отметьте Event ID и нажмите **Запустить выбранные**. LDA выполняет действие, проверяет журнал и откатывает временные объекты.
5. Отчёты лежат в `Reports\`.

Рядом с программой должна остаться папка `svc\` (`Lda.Svc.exe`) — она нужна для события 7036.

## 2. Командная строка

```bat
cli\lda.exe list
cli\lda.exe run --keys Microsoft-Windows-Security-Auditing:4688 Microsoft-Windows-Security-Auditing:4720
```

Событие 13 (завершение работы ОС) выполняется только с `--confirm`: это настоящая перезагрузка через 20 секунд. Отмена: `shutdown /a`.

Подробнее: [docs/USAGE.md](docs/USAGE.md).
