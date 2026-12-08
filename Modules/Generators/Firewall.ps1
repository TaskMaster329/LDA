Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4946' -Description 'FW rule added' -Handler {
    param($Context)
    $name = New-LdaTempFirewallRule -ExecutionId $Context.ExecutionId
    return @{ Success = $true; Status = 'GENERATED'; Message = "Добавлено правило $name"; Marker = $name }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4947' -Description 'FW rule modified' -Handler {
    param($Context)
    $name = New-LdaTempFirewallRule -ExecutionId $Context.ExecutionId
    Set-NetFirewallRule -DisplayName $name -Description "Modified $($Context.ExecutionId)" -ErrorAction Stop
    return @{ Success = $true; Status = 'GENERATED'; Message = "Изменено $name"; Marker = $name }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4948' -Description 'FW rule deleted' -Handler {
    param($Context)
    $name = New-LdaTempFirewallRule -ExecutionId $Context.ExecutionId
    Remove-NetFirewallRule -DisplayName $name -ErrorAction Stop
    return @{ Success = $true; Status = 'GENERATED'; Message = "Удалено $name"; Marker = $name }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:5447' -Description 'WFP filter changed' -Handler {
    param($Context)
    $name = New-LdaTempFirewallRule -ExecutionId $Context.ExecutionId
    return @{ Success = $true; Status = 'GENERATED'; Message = "Изменение WFP через правило $name"; Marker = $name }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4949' -Description 'FW reset defaults' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'SKIPPED'; Message = 'Сброс Windows Firewall запрещён политикой безопасности Lda'; Error = 'UNSUPPORTED' }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4950' -Description 'FW setting changed' -Handler {
    param($Context)
    if (-not $Context.Settings.execution.confirmIrreversible) {
        return @{ Success = $false; Status = 'SKIPPED'; Message = 'Требуется подтверждение изменения настроек Firewall'; Error = 'CONFIRM' }
    }
    # Minimal: toggle a notification setting on Private profile with restore
    $prev = Get-NetFirewallProfile -Profile Private
    try {
        $newVal = -not [bool]$prev.NotifyOnListen
        Set-NetFirewallProfile -Profile Private -NotifyOnListen $newVal -ErrorAction Stop
        Start-Sleep -Milliseconds 500
        Set-NetFirewallProfile -Profile Private -NotifyOnListen ([bool]$prev.NotifyOnListen) -ErrorAction SilentlyContinue
        return @{ Success = $true; Status = 'GENERATED'; Message = 'Изменён NotifyOnListen профиля Private (с восстановлением)' }
    }
    catch {
        return @{ Success = $false; Status = 'FAILED'; Message = $_.Exception.Message; Error = $_.Exception.Message }
    }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4954' -Description 'FW GPO applied' -Handler {
    param($Context)
    & gpupdate.exe /target:computer /force 2>&1 | Out-Null
    return @{ Success = $true; Status = 'GENERATED'; Message = 'gpupdate /force выполнен (4954 условно)' }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4956' -Description 'FW active profile' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = 'Смена активного профиля зависит от типа сети адаптера'; Error = 'MANUAL' }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4957' -Description 'FW rule empty set' -Handler {
    param($Context)
    $name = "Lda_FW_Empty_$($Context.ExecutionId.Substring($Context.ExecutionId.Length-6))"
    New-NetFirewallRule -DisplayName $name -Direction Inbound -Action Allow -Program 'C:\Lda\Nonexistent\app.exe' -Profile Any -ErrorAction Stop | Out-Null
    Register-LdaRollbackAction -ExecutionId $Context.ExecutionId -Type FirewallRule -Target $name -Marker $Context.ExecutionId
    return @{ Success = $true; Status = 'GENERATED'; Message = "Правило с пустым набором $name"; Marker = $name }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4958' -Description 'FW rule items missing' -Handler {
    param($Context)
    $name = "Lda_FW_Miss_$($Context.ExecutionId.Substring($Context.ExecutionId.Length-6))"
    New-NetFirewallRule -DisplayName $name -Direction Inbound -Action Allow -Protocol TCP -LocalPort 61998 -InterfaceAlias 'LdaFakeIf' -ErrorAction SilentlyContinue | Out-Null
    if (-not (Get-NetFirewallRule -DisplayName $name -ErrorAction SilentlyContinue)) {
        New-NetFirewallRule -DisplayName $name -Direction Inbound -Action Allow -Protocol TCP -LocalPort 61998 -ErrorAction Stop | Out-Null
    }
    Register-LdaRollbackAction -ExecutionId $Context.ExecutionId -Type FirewallRule -Target $name -Marker $Context.ExecutionId
    return @{ Success = $true; Status = 'GENERATED'; Message = "Правило $name (возможный 4958)"; Marker = $name }
}
