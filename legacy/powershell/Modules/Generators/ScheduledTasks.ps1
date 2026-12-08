Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4698' -Description 'Create task' -Handler {
    param($Context)
    $name = New-LdaTempScheduledTask -ExecutionId $Context.ExecutionId
    return @{ Success = $true; Status = 'GENERATED'; Message = "Создано задание $name"; Marker = $name }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4699' -Description 'Delete task' -Handler {
    param($Context)
    $name = New-LdaTempScheduledTask -ExecutionId $Context.ExecutionId
    Unregister-ScheduledTask -TaskName $name -Confirm:$false -ErrorAction Stop
    return @{ Success = $true; Status = 'GENERATED'; Message = "Удалено задание $name"; Marker = $name }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4700' -Description 'Enable task' -Handler {
    param($Context)
    $name = New-LdaTempScheduledTask -ExecutionId $Context.ExecutionId -Disabled
    Enable-ScheduledTask -TaskName $name -ErrorAction Stop | Out-Null
    return @{ Success = $true; Status = 'GENERATED'; Message = "Включено $name"; Marker = $name }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4701' -Description 'Disable task' -Handler {
    param($Context)
    $name = New-LdaTempScheduledTask -ExecutionId $Context.ExecutionId
    Disable-ScheduledTask -TaskName $name -ErrorAction Stop | Out-Null
    return @{ Success = $true; Status = 'GENERATED'; Message = "Отключено $name"; Marker = $name }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-Security-Auditing:4702' -Description 'Update task' -Handler {
    param($Context)
    $name = New-LdaTempScheduledTask -ExecutionId $Context.ExecutionId
    $task = Get-ScheduledTask -TaskName $name
    $task.Description = "Updated $($Context.ExecutionId)"
    Set-ScheduledTask -InputObject $task -ErrorAction Stop | Out-Null
    return @{ Success = $true; Status = 'GENERATED'; Message = "Обновлено $name"; Marker = $name }
}
