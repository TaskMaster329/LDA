Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4688' -Description 'Process create' -Handler {
    param($Context)
    $marker = $Context.Marker
    $p = Start-Process -FilePath 'cmd.exe' -ArgumentList "/c echo $marker & exit 0" -PassThru -WindowStyle Hidden -Wait
    return @{ Success = $true; Status = 'GENERATED'; Message = "Запущен процесс PID=$($p.Id)"; Marker = $marker }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4689' -Description 'Process exit' -Handler {
    param($Context)
    $marker = $Context.Marker
    $p = Start-Process -FilePath 'cmd.exe' -ArgumentList "/c echo $marker & exit 0" -PassThru -WindowStyle Hidden -Wait
    return @{ Success = $true; Status = 'GENERATED'; Message = "Завершён процесс PID=$($p.Id)"; Marker = $marker }
}
