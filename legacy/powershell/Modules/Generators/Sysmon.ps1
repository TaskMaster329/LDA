# Sysmon generators — use exported Test-LdaSysmonPresent (helpers in this file are not visible to handlers)

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Sysmon:1' -Description 'Sysmon process create' -Handler {
    param($Context)
    if (-not (Test-LdaSysmonPresent)) {
        return @{ Success = $false; Status = 'SKIPPED'; Message = 'Sysmon не установлен'; Error = 'NOT_AVAILABLE' }
    }
    $marker = $Context.Marker
    Start-Process -FilePath 'cmd.exe' -ArgumentList "/c echo $marker" -WindowStyle Hidden -Wait | Out-Null
    return @{ Success = $true; Status = 'GENERATED'; Message = 'Тестовый процесс для Sysmon 1'; Marker = $marker }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Sysmon:3' -Description 'Sysmon network' -Handler {
    param($Context)
    if (-not (Test-LdaSysmonPresent)) {
        return @{ Success = $false; Status = 'SKIPPED'; Message = 'Sysmon не установлен'; Error = 'NOT_AVAILABLE' }
    }
    try {
        Test-NetConnection -ComputerName 'example.com' -Port 80 -WarningAction SilentlyContinue | Out-Null
    }
    catch {
        try { Invoke-WebRequest -Uri 'http://example.com' -UseBasicParsing -TimeoutSec 5 | Out-Null } catch { }
    }
    return @{ Success = $true; Status = 'GENERATED'; Message = 'Исходящее соединение example.com:80 для Sysmon 3' }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Sysmon:5' -Description 'Sysmon process terminate' -Handler {
    param($Context)
    if (-not (Test-LdaSysmonPresent)) {
        return @{ Success = $false; Status = 'SKIPPED'; Message = 'Sysmon не установлен'; Error = 'NOT_AVAILABLE' }
    }
    $p = Start-Process -FilePath 'cmd.exe' -ArgumentList '/c ping -n 2 127.0.0.1 >nul' -PassThru -WindowStyle Hidden
    Start-Sleep -Milliseconds 200
    if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Milliseconds 400
    return @{ Success = $true; Status = 'GENERATED'; Message = "Завершён процесс PID=$($p.Id) для Sysmon 5" }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Sysmon:7' -Description 'Sysmon image load' -Handler {
    param($Context)
    if (-not (Test-LdaSysmonPresent)) {
        return @{ Success = $false; Status = 'SKIPPED'; Message = 'Sysmon не установлен'; Error = 'NOT_AVAILABLE' }
    }
    Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" `
        -ArgumentList @('-NoProfile', '-Command', '1+1') -WindowStyle Hidden -Wait | Out-Null
    return @{ Success = $true; Status = 'GENERATED'; Message = 'Запуск powershell для ImageLoad (Sysmon 7)' }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Sysmon:11' -Description 'Sysmon file create' -Handler {
    param($Context)
    if (-not (Test-LdaSysmonPresent)) {
        return @{ Success = $false; Status = 'SKIPPED'; Message = 'Sysmon не установлен'; Error = 'NOT_AVAILABLE' }
    }
    $short = $Context.Marker.Substring(0, [Math]::Min(12, $Context.Marker.Length))
    $path = Join-Path $Context.StateDir ("LDA_{0}.txt" -f $short)
    Set-Content -Path $path -Value ("marker={0}" -f $Context.Marker) -Encoding UTF8
    & $Context.RegisterRollback 'File' $path @{ Path = $path }
    return @{ Success = $true; Status = 'GENERATED'; Message = "Создан файл $path"; Marker = $Context.Marker }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Sysmon:12' -Description 'Sysmon registry create/delete' -Handler {
    param($Context)
    if (-not (Test-LdaSysmonPresent)) {
        return @{ Success = $false; Status = 'SKIPPED'; Message = 'Sysmon не установлен'; Error = 'NOT_AVAILABLE' }
    }
    $key = "HKCU:\Software\LDA\Temp_$($Context.Marker.Substring(0,8))"
    New-Item -Path $key -Force | Out-Null
    Remove-Item -Path $key -Recurse -Force -ErrorAction SilentlyContinue
    return @{ Success = $true; Status = 'GENERATED'; Message = "Создан/удалён ключ $key" }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Sysmon:13' -Description 'Sysmon registry value set' -Handler {
    param($Context)
    if (-not (Test-LdaSysmonPresent)) {
        return @{ Success = $false; Status = 'SKIPPED'; Message = 'Sysmon не установлен'; Error = 'NOT_AVAILABLE' }
    }
    $key = 'HKCU:\Software\LDA'
    if (-not (Test-Path $key)) { New-Item -Path $key -Force | Out-Null }
    $name = 'Marker_' + $Context.Marker.Substring(0, 8)
    New-ItemProperty -Path $key -Name $name -Value $Context.Marker -PropertyType String -Force | Out-Null
    & $Context.RegisterRollback 'RegistryValue' $key @{ ValueName = $name; Existed = $false; Previous = $null }
    return @{ Success = $true; Status = 'GENERATED'; Message = "Записано $key\$name" }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Sysmon:15' -Description 'Sysmon ADS' -Handler {
    param($Context)
    if (-not (Test-LdaSysmonPresent)) {
        return @{ Success = $false; Status = 'SKIPPED'; Message = 'Sysmon не установлен'; Error = 'NOT_AVAILABLE' }
    }
    $base = Join-Path $Context.StateDir ("LDA_ads_{0}.txt" -f $Context.Marker.Substring(0, 8))
    Set-Content -Path $base -Value 'base' -Encoding ASCII
    $ads = $base + ':Zone.Identifier'
    Set-Content -Path $ads -Value "[ZoneTransfer]`r`nZoneId=3" -Encoding ASCII -ErrorAction SilentlyContinue
    & $Context.RegisterRollback 'File' $base @{ Path = $base }
    return @{ Success = $true; Status = 'GENERATED'; Message = "Создан ADS $ads" }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Sysmon:17' -Description 'Sysmon pipe create' -Handler {
    param($Context)
    if (-not (Test-LdaSysmonPresent)) {
        return @{ Success = $false; Status = 'SKIPPED'; Message = 'Sysmon не установлен'; Error = 'NOT_AVAILABLE' }
    }
    $name = 'LDA_' + $Context.Marker.Substring(0, 8)
    $pipe = $null
    try {
        $pipe = New-Object System.IO.Pipes.NamedPipeServerStream($name, [System.IO.Pipes.PipeDirection]::InOut, 1, [System.IO.Pipes.PipeTransmissionMode]::Byte, [System.IO.Pipes.PipeOptions]::Asynchronous)
        Start-Sleep -Milliseconds 500
    }
    finally {
        if ($pipe) { $pipe.Dispose() }
    }
    return @{ Success = $true; Status = 'GENERATED'; Message = "Named pipe \\.\pipe\${name}" }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Sysmon:18' -Description 'Sysmon pipe connect' -Handler {
    param($Context)
    if (-not (Test-LdaSysmonPresent)) {
        return @{ Success = $false; Status = 'SKIPPED'; Message = 'Sysmon не установлен'; Error = 'NOT_AVAILABLE' }
    }
    $name = 'LDA_c_' + $Context.Marker.Substring(0, 8)
    $server = $null
    $client = $null
    try {
        $server = New-Object System.IO.Pipes.NamedPipeServerStream($name, [System.IO.Pipes.PipeDirection]::InOut, 1)
        $ar = $server.BeginWaitForConnection($null, $null)
        $client = New-Object System.IO.Pipes.NamedPipeClientStream('.', $name, [System.IO.Pipes.PipeDirection]::InOut)
        $client.Connect(1500)
        $server.EndWaitForConnection($ar)
        Start-Sleep -Milliseconds 300
    }
    catch {
        return @{ Success = $true; Status = 'GENERATED'; Message = "Pipe connect attempted: $($_.Exception.Message)" }
    }
    finally {
        if ($client) { $client.Dispose() }
        if ($server) { $server.Dispose() }
    }
    return @{ Success = $true; Status = 'GENERATED'; Message = "Pipe connect \\.\pipe\${name}" }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Sysmon:22' -Description 'Sysmon DNS' -Handler {
    param($Context)
    if (-not (Test-LdaSysmonPresent)) {
        return @{ Success = $false; Status = 'SKIPPED'; Message = 'Sysmon не установлен'; Error = 'NOT_AVAILABLE' }
    }
    try {
        Resolve-DnsName -Name 'example.com' -Type A -ErrorAction Stop | Out-Null
    }
    catch {
        nslookup example.com 2>$null | Out-Null
    }
    # Extra query to increase chance config captures it
    try { [System.Net.Dns]::GetHostAddresses('example.org') | Out-Null } catch { }
    return @{ Success = $true; Status = 'GENERATED'; Message = 'DNS-запрос example.com для Sysmon 22' }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Sysmon:23' -Description 'Sysmon file delete' -Handler {
    param($Context)
    if (-not (Test-LdaSysmonPresent)) {
        return @{ Success = $false; Status = 'SKIPPED'; Message = 'Sysmon не установлен'; Error = 'NOT_AVAILABLE' }
    }
    $path = Join-Path $env:TEMP ("LDA_del_{0}.txt" -f $Context.Marker.Substring(0, 8))
    Set-Content -Path $path -Value 'delete-me' -Encoding UTF8
    Start-Sleep -Milliseconds 200
    Remove-Item -Path $path -Force -ErrorAction SilentlyContinue
    return @{ Success = $true; Status = 'GENERATED'; Message = "Создан и удалён $path" }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Sysmon:2' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = 'Требуется ручное действие (изменение timestamp)' }
}
Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Sysmon:4' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = 'Перезапуск службы Sysmon — только вручную' }
}
Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Sysmon:6' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = 'Загрузка драйвера — только вручную' }
}
Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Sysmon:10' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = 'ProcessAccess — только вручную' }
}
Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Sysmon:25' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'SKIPPED'; Message = 'ProcessTampering запрещён для автогенерации'; Error = 'UNSUPPORTED' }
}
