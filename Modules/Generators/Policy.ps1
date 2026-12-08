Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4719' -Description 'Audit policy changed' -Handler {
    param($Context)
    # Flip a low-noise subcategory briefly (already snapshotted by ExecutionManager)
    Enable-LdaAuditSubcategory -Subcategory 'Process Creation' -Success
    Start-Sleep -Milliseconds 300
    return @{ Success = $true; Status = 'GENERATED'; Message = 'Изменена политика аудита (Process Creation)' }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:6144' -Description 'GPO security applied' -Handler {
    param($Context)
    & gpupdate.exe /target:computer /force 2>&1 | Out-Null
    return @{ Success = $true; Status = 'GENERATED'; Message = 'gpupdate /force' }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:6145' -Description 'GPO security errors' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = 'Намеренная поломка GPO запрещена'; Error = 'MANUAL' }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4826' -Description 'BCD loaded' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'SKIPPED'; Message = '4826 возникает при загрузке BCD (обычно при старте ОС). Требуется перезагрузка.'; Error = 'REBOOT_REQUIRED' }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4819' -Description 'Central Access Policies' -Handler {
    param($Context)
    if (-not $Context.DomainConsent) {
        return @{ Success = $false; Status = 'SKIPPED'; Message = 'CAP/DAC требуют Domain Mode и согласие'; Error = 'DOMAIN_REQUIRED' }
    }
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = 'Требуется изменение Central Access Policy в домене'; Error = 'MANUAL' }
}
