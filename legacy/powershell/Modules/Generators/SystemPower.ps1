$rebootHandler = {
    param($Context)
    return @{
        Success = $false
        Status  = 'SKIPPED'
        Message = "Событие $($Context.Event.EventId) требует контролируемой перезагрузки. Сохраните состояние и подтвердите reboot в GUI."
        Error   = 'REBOOT_REQUIRED'
    }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4609' -Handler $rebootHandler
Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Kernel-General:12' -Handler $rebootHandler
Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Kernel-General:13' -Handler $rebootHandler
Register-LdaGenerator -CatalogKey 'User32:1074' -Handler $rebootHandler
Register-LdaGenerator -CatalogKey 'EventLog:6005' -Handler $rebootHandler
Register-LdaGenerator -CatalogKey 'EventLog:6006' -Handler $rebootHandler

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Kernel-Power:41' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'SKIPPED'; Message = 'Event 41: безопасная генерация запрещена (сбой питания/зависание)'; Error = 'UNSUPPORTED' }
}

Register-LdaGenerator -CatalogKey 'EventLog:6008' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'SKIPPED'; Message = 'Event 6008: имитация аварийного завершения запрещена'; Error = 'UNSUPPORTED' }
}
