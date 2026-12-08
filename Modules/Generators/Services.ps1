Register-LdaGenerator -CatalogKey 'Service Control Manager:7045' -Description 'Service installed SCM' -Handler {
    param($Context)
    $name = New-LdaTempService -ExecutionId $Context.ExecutionId
    return @{ Success = $true; Status = 'GENERATED'; Message = "Создана служба $name"; Marker = $name }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4697' -Description 'Service installed Security' -Handler {
    param($Context)
    $name = New-LdaTempService -ExecutionId $Context.ExecutionId
    return @{ Success = $true; Status = 'GENERATED'; Message = "Служба $name (Security 4697)"; Marker = $name }
}

Register-LdaGenerator -CatalogKey 'Service Control Manager:7036' -Description 'Service state change' -Handler {
    param($Context)
    # Use a temp service; start may fail for cmd.exe binPath - try powershell host service pattern
    $short = ($Context.ExecutionId -replace '[^a-zA-Z0-9]', '')
    if ($short.Length -gt 8) { $short = $short.Substring($short.Length - 8) }
    $name = "LdaSvc$short"
    # Use existing harmless approach: create pointing to svchost won't work without proper service DLL.
    # Start Spooler is forbidden (real service). Instead create service and attempt start; 7036 fires on stop of our failed start attempts for some paths.
    # Better: toggle a Lda service with binPath powershell -NoProfile -Command "Start-Sleep 2"
    $bin = 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe -NoProfile -WindowStyle Hidden -Command "Start-Sleep -Seconds 2; exit 0"'
    $name = New-LdaTempService -ExecutionId $Context.ExecutionId -BinPath $bin
    $startOut = & sc.exe start $name 2>&1
    Start-Sleep -Seconds 1
    & sc.exe stop $name 2>&1 | Out-Null
    return @{ Success = $true; Status = 'GENERATED'; Message = "Start/Stop $name ($startOut)"; Marker = $name }
}

Register-LdaGenerator -CatalogKey 'Service Control Manager:7000' -Description 'Service failed to start' -Handler {
    param($Context)
    $name = New-LdaTempService -ExecutionId $Context.ExecutionId -InvalidBinPath
    & sc.exe start $name 2>&1 | Out-Null
    return @{ Success = $true; Status = 'GENERATED'; Message = "Ожидаемый сбой старта $name"; Marker = $name }
}

Register-LdaGenerator -CatalogKey 'Service Control Manager:7001' -Description 'Dependency failed' -Handler {
    param($Context)
    $dep = New-LdaTempService -ExecutionId $Context.ExecutionId -InvalidBinPath
    $short = ($Context.ExecutionId -replace '[^a-zA-Z0-9]', '')
    if ($short.Length -gt 6) { $short = $short.Substring($short.Length - 6) }
    $name = "LdaD$short"
    $bin = 'C:\Windows\System32\cmd.exe /c exit 0'
    & sc.exe create $name binPath= $bin start= demand depend= $dep 2>&1 | Out-Null
    Register-LdaRollbackAction -ExecutionId $Context.ExecutionId -Type Service -Target $name -Marker $Context.ExecutionId
    & sc.exe start $name 2>&1 | Out-Null
    return @{ Success = $true; Status = 'GENERATED'; Message = "Dependency fail $name depends on $dep"; Marker = $name }
}

Register-LdaGenerator -CatalogKey 'Service Control Manager:7023' -Description 'Service terminated with error' -Handler {
    param($Context)
    $bin = 'C:\Windows\System32\cmd.exe /c exit 1'
    $name = New-LdaTempService -ExecutionId $Context.ExecutionId -BinPath $bin
    & sc.exe start $name 2>&1 | Out-Null
    return @{ Success = $true; Status = 'GENERATED'; Message = "Service exit error $name"; Marker = $name }
}

foreach ($id in 7009, 7011, 7031, 7034) {
    $key = "Service Control Manager:$id"
    $handler = {
        param($Context)
        return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = "Безопасная автогенерация SCM $($Context.Event.EventId) не реализована без риска для системы"; Error = 'MANUAL' }
    }.GetNewClosure()
    Register-LdaGenerator -CatalogKey $key -Description "SCM $id manual" -Handler $handler
}
