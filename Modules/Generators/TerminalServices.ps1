Register-LdaGenerator -CatalogKey 'Microsoft-Windows-TerminalServices-LocalSessionManager:21' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = 'Требуется реальный RDP logon (Event 21)'; Error = 'RDP_REQUIRED' }
}

Register-LdaGenerator -CatalogKey 'Microsoft-Windows-TerminalServices-LocalSessionManager:25' -Handler {
    param($Context)
    return @{ Success = $false; Status = 'MANUAL_REQUIRED'; Message = 'Требуется реальное RDP reconnect (Event 25)'; Error = 'RDP_REQUIRED' }
}
