# Lda — матрица покрытия Event ID

Источник метаданных: локальный `Get-WinEvent -ListProvider`, classic Event Log samples, документация Microsoft Auditing.

Ключ каталога: `Provider:EventId` (Event ID сам по себе не уникален).

| Event ID | Provider | Channel | Категория | Support | Rollback | Метод |
|---:|---|---|---|---|---|---|
| 4609 | Microsoft-Windows-Security-Auditing | Security | Power | CONDITIONAL | IRREVERSIBLE | Reboot confirm |
| 4826 | Microsoft-Windows-Security-Auditing | Security | Policy | CONDITIONAL | NOT_REQUIRED | Boot / BCD |
| 12 | Microsoft-Windows-Kernel-General | System | System | CONDITIONAL | NOT_REQUIRED | OS start |
| 13 | Microsoft-Windows-Kernel-General | System | Power | CONDITIONAL | NOT_REQUIRED | OS shutdown time |
| 41 | Microsoft-Windows-Kernel-Power | System | Power | UNSUPPORTED | IRREVERSIBLE | Запрещено |
| 1074 | User32 | System | Power | CONDITIONAL | IRREVERSIBLE | Shutdown initiated |
| 6005 | EventLog | System | System | CONDITIONAL | NOT_REQUIRED | Event Log start |
| 6006 | EventLog | System | System | CONDITIONAL | NOT_REQUIRED | Event Log stop |
| 6008 | EventLog | System | Power | UNSUPPORTED | IRREVERSIBLE | Unexpected shutdown |
| 4688 | Microsoft-Windows-Security-Auditing | Security | Process | SUPPORTED | NOT_REQUIRED | Process create |
| 4689 | Microsoft-Windows-Security-Auditing | Security | Process | SUPPORTED | NOT_REQUIRED | Process exit |
| 1 | Microsoft-Windows-Sysmon | Microsoft-Windows-Sysmon/Operational | Sysmon | CONDITIONAL | NOT_REQUIRED | Sysmon process |
| 6416 | Microsoft-Windows-Security-Auditing | Security | Device | MANUAL | NOT_REQUIRED | External device |
| 1033 | MsiInstaller | Application | Installer | CONDITIONAL | REVERSIBLE | MSI install |
| 1034 | MsiInstaller | Application | Installer | CONDITIONAL | NOT_REQUIRED | MSI uninstall |
| 11707 | MsiInstaller | Application | Installer | CONDITIONAL | REVERSIBLE | Install success |
| 11728 | MsiInstaller | Application | Installer | CONDITIONAL | PARTIAL | Configure/repair |
| 4624 | Microsoft-Windows-Security-Auditing | Security | Logon | SUPPORTED | NOT_REQUIRED | Successful logon |
| 4625 | Microsoft-Windows-Security-Auditing | Security | Logon | SUPPORTED | NOT_REQUIRED | Failed logon |
| 4634 | Microsoft-Windows-Security-Auditing | Security | Logon | SUPPORTED | NOT_REQUIRED | Logoff |
| 4647 | Microsoft-Windows-Security-Auditing | Security | Logon | CONDITIONAL | NOT_REQUIRED | User logoff |
| 21 | Microsoft-Windows-TerminalServices-LocalSessionManager | .../Operational | TerminalServices | CONDITIONAL | NOT_REQUIRED | RDP logon |
| 25 | Microsoft-Windows-TerminalServices-LocalSessionManager | .../Operational | TerminalServices | MANUAL | NOT_REQUIRED | RDP reconnect |
| 4771 | Microsoft-Windows-Security-Auditing | Security | Logon | CONDITIONAL | NOT_REQUIRED | Kerberos |
| 4776 | Microsoft-Windows-Security-Auditing | Security | Logon | SUPPORTED | NOT_REQUIRED | Credential validation |
| 4778 | Microsoft-Windows-Security-Auditing | Security | Logon | MANUAL | NOT_REQUIRED | Session reconnect |
| 4779 | Microsoft-Windows-Security-Auditing | Security | Logon | MANUAL | NOT_REQUIRED | Session disconnect |
| 4672 | Microsoft-Windows-Security-Auditing | Security | Privilege | SUPPORTED | REVERSIBLE | Special privileges |
| 4673 | Microsoft-Windows-Security-Auditing | Security | Privilege | CONDITIONAL | NOT_REQUIRED | Privileged service |
| 4720 | Microsoft-Windows-Security-Auditing | Security | AccountManagement | SUPPORTED | REVERSIBLE | Create user |
| 4722 | Microsoft-Windows-Security-Auditing | Security | AccountManagement | SUPPORTED | REVERSIBLE | Enable user |
| 4726 | Microsoft-Windows-Security-Auditing | Security | AccountManagement | SUPPORTED | NOT_REQUIRED | Delete temp user |
| 4738 | Microsoft-Windows-Security-Auditing | Security | AccountManagement | SUPPORTED | REVERSIBLE | Change user |
| 4725 | Microsoft-Windows-Security-Auditing | Security | AccountManagement | SUPPORTED | REVERSIBLE | Disable user |
| 4740 | Microsoft-Windows-Security-Auditing | Security | AccountManagement | CONDITIONAL | REVERSIBLE | Lockout |
| 4723 | Microsoft-Windows-Security-Auditing | Security | AccountManagement | SUPPORTED | REVERSIBLE | Change password |
| 4724 | Microsoft-Windows-Security-Auditing | Security | AccountManagement | SUPPORTED | REVERSIBLE | Reset password |
| 4741 | Microsoft-Windows-Security-Auditing | Security | AccountManagement | CONDITIONAL | REVERSIBLE | Computer account (AD) |
| 4728 | Microsoft-Windows-Security-Auditing | Security | AccountManagement | CONDITIONAL | REVERSIBLE | Global group (AD) |
| 4732 | Microsoft-Windows-Security-Auditing | Security | AccountManagement | SUPPORTED | REVERSIBLE | Local group member |
| 4756 | Microsoft-Windows-Security-Auditing | Security | AccountManagement | CONDITIONAL | REVERSIBLE | Universal group (AD) |
| 4656 | Microsoft-Windows-Security-Auditing | Security | ObjectAccess | SUPPORTED | REVERSIBLE | Object handle |
| 4674 | Microsoft-Windows-Security-Auditing | Security | Privilege | CONDITIONAL | PARTIAL | Privileged object |
| 4698 | Microsoft-Windows-Security-Auditing | Security | TaskScheduler | SUPPORTED | REVERSIBLE | Create task |
| 4699 | Microsoft-Windows-Security-Auditing | Security | TaskScheduler | SUPPORTED | NOT_REQUIRED | Delete task |
| 4700 | Microsoft-Windows-Security-Auditing | Security | TaskScheduler | SUPPORTED | REVERSIBLE | Enable task |
| 4701 | Microsoft-Windows-Security-Auditing | Security | TaskScheduler | SUPPORTED | REVERSIBLE | Disable task |
| 4702 | Microsoft-Windows-Security-Auditing | Security | TaskScheduler | SUPPORTED | REVERSIBLE | Update task |
| 7045 | Service Control Manager | System | Service | SUPPORTED | REVERSIBLE | Service installed |
| 4697 | Microsoft-Windows-Security-Auditing | Security | Service | SUPPORTED | REVERSIBLE | Service installed (Security) |
| 7000 | Service Control Manager | System | Service | CONDITIONAL | REVERSIBLE | Service start fail |
| 7001 | Service Control Manager | System | Service | CONDITIONAL | REVERSIBLE | Dependency fail |
| 7009 | Service Control Manager | System | Service | MANUAL | NOT_REQUIRED | Service timeout |
| 7011 | Service Control Manager | System | Service | MANUAL | NOT_REQUIRED | Transaction timeout |
| 7023 | Service Control Manager | System | Service | CONDITIONAL | REVERSIBLE | Service error exit |
| 7031 | Service Control Manager | System | Service | MANUAL | NOT_REQUIRED | Unexpected terminate |
| 7034 | Service Control Manager | System | Service | MANUAL | NOT_REQUIRED | Service crash |
| 7036 | Service Control Manager | System | Service | SUPPORTED | REVERSIBLE | Service state |
| 5447 | Microsoft-Windows-Security-Auditing | Security | Firewall | CONDITIONAL | REVERSIBLE | WFP filter |
| 4946 | Microsoft-Windows-Security-Auditing | Security | Firewall | SUPPORTED | REVERSIBLE | FW rule add |
| 4947 | Microsoft-Windows-Security-Auditing | Security | Firewall | SUPPORTED | REVERSIBLE | FW rule modify |
| 4948 | Microsoft-Windows-Security-Auditing | Security | Firewall | SUPPORTED | NOT_REQUIRED | FW rule delete |
| 4949 | Microsoft-Windows-Security-Auditing | Security | Firewall | UNSUPPORTED | IRREVERSIBLE | FW reset (запрещено) |
| 4950 | Microsoft-Windows-Security-Auditing | Security | Firewall | CONDITIONAL | REVERSIBLE | FW setting |
| 4954 | Microsoft-Windows-Security-Auditing | Security | Firewall | CONDITIONAL | NOT_REQUIRED | FW GPO |
| 4956 | Microsoft-Windows-Security-Auditing | Security | Firewall | CONDITIONAL | PARTIAL | Active profile |
| 4957 | Microsoft-Windows-Security-Auditing | Security | Firewall | CONDITIONAL | REVERSIBLE | Rule empty set |
| 4958 | Microsoft-Windows-Security-Auditing | Security | Firewall | CONDITIONAL | REVERSIBLE | Rule items missing |
| 4819 | Microsoft-Windows-Security-Auditing | Security | Policy | CONDITIONAL | PARTIAL | Central Access Policy |
| 4719 | Microsoft-Windows-Security-Auditing | Security | Policy | SUPPORTED | REVERSIBLE | Audit policy change |
| 6144 | Microsoft-Windows-Security-Auditing | Security | Policy | CONDITIONAL | NOT_REQUIRED | GPO applied |
| 6145 | Microsoft-Windows-Security-Auditing | Security | Policy | MANUAL | NOT_REQUIRED | GPO errors |
| 22 | Microsoft-Windows-Sysmon | Microsoft-Windows-Sysmon/Operational | Sysmon | CONDITIONAL | NOT_REQUIRED | DNS query |

## Сводка

| SupportStatus | Кол-во |
|---|---:|
| SUPPORTED | 28 |
| CONDITIONAL | 33 |
| MANUAL | 9 |
| UNSUPPORTED | 3 |
| **Всего (без дубликатов)** | **73** |

## Примечания

- Дубликат `6416` в исходном списке требований сведён к одной записи.
- Sysmon Event `1` и `22` привязаны только к `Microsoft-Windows-Sysmon`.
- Kernel-General `13` на целевой системе — время завершения работы ОС (не смена часов).
- `4949` (reset firewall) намеренно UNSUPPORTED.
- `41` / `6008` намеренно UNSUPPORTED (без crash/power-loss).
