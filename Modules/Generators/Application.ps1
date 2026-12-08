Register-LdaGenerator -CatalogKey 'Application:1' -Description 'Application info write' -Handler {
    param($Context)
    $marker = [string]$Context.Marker
    $msg = "LDA test event marker=$marker"
    try {
        Write-EventLog -LogName Application -Source Application -EventId 1 -EntryType Information -Message $msg -ErrorAction Stop
    }
    catch {
        try {
            if (-not [System.Diagnostics.EventLog]::SourceExists('LDA')) {
                New-EventLog -LogName Application -Source 'LDA' -ErrorAction Stop
            }
            Write-EventLog -LogName Application -Source 'LDA' -EventId 1 -EntryType Information -Message $msg -ErrorAction Stop
        }
        catch {
            return @{ Success = $false; Status = 'FAILED'; Message = $_.Exception.Message; Error = $_.Exception.Message }
        }
    }
    return @{ Success = $true; Status = 'GENERATED'; Message = 'Запись в Application EventId=1'; Marker = $marker }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-RestartManager:10000' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = 'Появляется при msiexec с занятыми файлами' }
}
Register-LdaGenerator -CatalogKey 'Microsoft-Windows-RestartManager:10001' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = 'Появляется при завершении сессии Restart Manager' }
}
Register-LdaGenerator -CatalogKey 'Application:1000' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = 'Application Error — только вручную' }
}
Register-LdaGenerator -CatalogKey 'Application:1001' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = 'WER 1001 — только вручную' }
}
Register-LdaGenerator -CatalogKey 'Application:1002' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = 'Application Hang — только вручную' }
}
Register-LdaGenerator -CatalogKey '.NET Runtime:1026' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = '.NET Runtime error — только вручную' }
}
Register-LdaGenerator -CatalogKey 'ESENT:102' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = 'ESENT — только наблюдение' }
}
Register-LdaGenerator -CatalogKey 'ESENT:105' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = 'ESENT — только наблюдение' }
}
Register-LdaGenerator -CatalogKey 'SideBySide:33' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = 'SideBySide — только вручную' }
}
Register-LdaGenerator -CatalogKey 'VSS:8224' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = 'VSS — только вручную' }
}
Register-LdaGenerator -CatalogKey 'Software Protection Platform Service:903' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = 'SPP — только наблюдение' }
}
Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Application-Experience:500' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = 'Application Experience — только наблюдение' }
}
