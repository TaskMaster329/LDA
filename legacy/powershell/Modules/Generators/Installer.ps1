function Get-LdaTestMsi {
    Join-Path (Get-LdaRoot) 'Assets\LDATest.msi'
}

Register-LdaGenerator -CatalogKey 'MsiInstaller:1033' -Handler {
    param($Context)
    $msi = Get-LdaTestMsi
    if (-not (Test-Path $msi)) {
        return @{ Success = $false; Status = 'SKIPPED'; Message = 'Нет Assets\LDATest.msi — положите тестовый пакет'; Error = 'MSI_MISSING' }
    }
    $log = Join-Path $Context.StateDir 'msi_install.log'
    $p = Start-Process -FilePath 'msiexec.exe' -ArgumentList "/i `"$msi`" /qn /norestart /l*v `"$log`"" -Wait -PassThru
    return @{ Success = ($p.ExitCode -eq 0 -or $p.ExitCode -eq 3010); Status = 'GENERATED'; Message = "msiexec exit=$($p.ExitCode)" }
}

Register-LdaGenerator -CatalogKey 'MsiInstaller:11707' -Handler {
    param($Context)
    $msi = Get-LdaTestMsi
    if (-not (Test-Path $msi)) {
        return @{ Success = $false; Status = 'SKIPPED'; Message = 'Нет Assets\LDATest.msi'; Error = 'MSI_MISSING' }
    }
    $log = Join-Path $Context.StateDir 'msi_11707.log'
    $p = Start-Process -FilePath 'msiexec.exe' -ArgumentList "/i `"$msi`" /qn /norestart /l*v `"$log`"" -Wait -PassThru
    return @{ Success = ($p.ExitCode -eq 0 -or $p.ExitCode -eq 3010); Status = 'GENERATED'; Message = "Install completed exit=$($p.ExitCode)" }
}

Register-LdaGenerator -CatalogKey 'MsiInstaller:1034' -Handler {
    param($Context)
    $msi = Get-LdaTestMsi
    if (-not (Test-Path $msi)) {
        return @{ Success = $false; Status = 'SKIPPED'; Message = 'Нет Assets\LDATest.msi'; Error = 'MSI_MISSING' }
    }
    $log = Join-Path $Context.StateDir 'msi_uninstall.log'
    $p = Start-Process -FilePath 'msiexec.exe' -ArgumentList "/x `"$msi`" /qn /norestart /l*v `"$log`"" -Wait -PassThru
    return @{ Success = ($p.ExitCode -eq 0 -or $p.ExitCode -eq 1605 -or $p.ExitCode -eq 3010); Status = 'GENERATED'; Message = "Uninstall exit=$($p.ExitCode)" }
}

Register-LdaGenerator -CatalogKey 'MsiInstaller:11728' -Handler {
    param($Context)
    $msi = Get-LdaTestMsi
    if (-not (Test-Path $msi)) {
        return @{ Success = $false; Status = 'SKIPPED'; Message = 'Нет Assets\LDATest.msi'; Error = 'MSI_MISSING' }
    }
    $log = Join-Path $Context.StateDir 'msi_repair.log'
    $p = Start-Process -FilePath 'msiexec.exe' -ArgumentList "/f `"$msi`" /qn /norestart /l*v `"$log`"" -Wait -PassThru
    return @{ Success = ($p.ExitCode -eq 0 -or $p.ExitCode -eq 3010); Status = 'GENERATED'; Message = "Repair/configure exit=$($p.ExitCode)" }
}

Register-LdaGenerator -CatalogKey 'MsiInstaller:1040' -Handler {
    param($Context)
    $msi = Get-LdaTestMsi
    if (-not (Test-Path $msi)) {
        return @{ Success = $false; Status = 'SKIPPED'; Message = 'Нет Assets\LDATest.msi'; Error = 'MSI_MISSING' }
    }
    $log = Join-Path $Context.StateDir 'msi_1040.log'
    $p = Start-Process -FilePath 'msiexec.exe' -ArgumentList "/i `"$msi`" /qn /norestart /l*v `"$log`"" -Wait -PassThru
    return @{ Success = ($p.ExitCode -eq 0 -or $p.ExitCode -eq 3010); Status = 'GENERATED'; Message = "Transaction start / install exit=$($p.ExitCode)" }
}

Register-LdaGenerator -CatalogKey 'MsiInstaller:1042' -Handler {
    param($Context)
    $msi = Get-LdaTestMsi
    if (-not (Test-Path $msi)) {
        return @{ Success = $false; Status = 'SKIPPED'; Message = 'Нет Assets\LDATest.msi'; Error = 'MSI_MISSING' }
    }
    $log = Join-Path $Context.StateDir 'msi_1042.log'
    $p = Start-Process -FilePath 'msiexec.exe' -ArgumentList "/x `"$msi`" /qn /norestart /l*v `"$log`"" -Wait -PassThru
    return @{ Success = ($p.ExitCode -eq 0 -or $p.ExitCode -eq 1605 -or $p.ExitCode -eq 3010); Status = 'GENERATED'; Message = "Transaction end / uninstall exit=$($p.ExitCode)" }
}

