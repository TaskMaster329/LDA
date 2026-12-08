Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:6416' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = 'Подключите тестовое USB/внешнее устройство для Event 6416'; Error = 'MANUAL' }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4656' -Handler {
    param($Context)
    $path = New-LdaTempFile -ExecutionId $Context.ExecutionId -Content "audit-$($Context.ExecutionId)"
    Set-LdaFileAudit -Path $path
    # Access file to generate handle request
    Get-Content -Path $path -ErrorAction SilentlyContinue | Out-Null
    [System.IO.File]::OpenRead($path).Close()
    return @{ Success = $true; Status = 'GENERATED'; Message = "Доступ к аудируемому файлу $path"; Marker = $Context.ExecutionId }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4673' -Handler {
    param($Context)
    # Privileged service call is environment-specific; attempt a privileged local operation
    try {
        $null = Get-Acl -Path 'C:\Windows\System32\config' -ErrorAction Stop
        return @{ Success = $true; Status = 'GENERATED'; Message = 'Попытка привилегированной операции (4673 условно)' }
    }
    catch {
        return @{ Success = $false; Status = 'SKIPPED'; Message = "4673 не удалось безопасно вызвать: $($_.Exception.Message)"; Error = $_.Exception.Message }
    }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4674' -Handler {
    param($Context)
    try {
        $path = New-LdaTempFile -ExecutionId $Context.ExecutionId
        Set-LdaFileAudit -Path $path
        Get-Content $path | Out-Null
        return @{ Success = $true; Status = 'GENERATED'; Message = 'Операция над объектом с аудитом (4674 условно)' }
    }
    catch {
        return @{ Success = $false; Status = 'FAILED'; Message = $_.Exception.Message; Error = $_.Exception.Message }
    }
}
