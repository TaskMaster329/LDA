$ErrorActionPreference = 'Stop'

$xamlPath = Join-Path $PSScriptRoot 'MainWindow.xaml'
[xml]$xaml = Get-Content -Path $xamlPath -Raw -Encoding UTF8
$reader = New-Object System.Xml.XmlNodeReader $xaml
$window = [Windows.Markup.XamlReader]::Load($reader)

function Get-Ui([string]$Name) { $window.FindName($Name) }

function Get-BrandTitle {
    param([string]$Suffix)
    if ($Suffix) { return "LDA — $Suffix" }
    return 'LDA'
}

function Get-GenerationStatusRu([string]$Status) {
    switch ($Status) {
        'PENDING'         { 'В очереди' }
        'PREPARING'       { 'Подготовка' }
        'GENERATING'      { 'Выполняется' }
        'VERIFYING'       { 'Проверка журнала' }
        'GENERATED'       { 'Успех' }
        'TIMEOUT'         { 'Таймаут' }
        'FAILED'          { 'Ошибка' }
        'SKIPPED'         { 'Пропущено' }
        'MANUAL_REQUIRED' { 'Нужны ручные шаги' }
        'ROLLBACK'        { 'Откат' }
        default           { if ($Status) { $Status } else { '' } }
    }
}

function Get-RollbackStatusRu([string]$Status) {
    switch ($Status) {
        'PENDING'         { 'Ожидание' }
        'ROLLED_BACK'     { 'Откат выполнен' }
        'ROLLBACK_FAILED' { 'Ошибка отката' }
        'NOT_REQUIRED'    { 'Не нужен' }
        'SKIPPED'         { 'Пропущен' }
        default           { if ($Status) { $Status } else { '' } }
    }
}

function Get-ChannelShort([string]$Channel) {
    if ($Channel -eq 'Microsoft-Windows-Sysmon/Operational') { return 'Sysmon' }
    if ($Channel -like 'Microsoft-Windows-TerminalServices*') { return 'RDP' }
    if ($Channel) { return $Channel }
    return ''
}

$script:Catalog = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
$script:Visible = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
$script:Results = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
$script:Cancel = [hashtable]::Synchronized(@{ CancelRequested = $false })
$script:IsDark = $true
$script:LastBatch = $null
$script:ActiveNav = 'PageDashboard'

function Set-ActiveNav([string]$PageName) {
    $map = @{
        PageDashboard = 'NavDashboard'
        PageCatalog   = 'NavCatalog'
        PageDetails   = 'NavDetails'
        PageExecution = 'NavExecution'
        PageSettings  = 'NavSettings'
        PageReports   = 'NavReports'
    }
    foreach ($key in $map.Keys) {
        $btn = Get-Ui $map[$key]
        if (-not $btn) { continue }
        if ($key -eq $PageName) {
            $btn.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#1E3A5F')
            $btn.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#F8FAFC')
        }
        else {
            $btn.Background = [System.Windows.Media.Brushes]::Transparent
            $btn.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#CBD5E1')
        }
    }
}

function Show-Page([string]$Name) {
    foreach ($p in @('PageDashboard', 'PageCatalog', 'PageDetails', 'PageExecution', 'PageSettings', 'PageReports', 'PageInsights')) {
        $ctrl = Get-Ui $p
        if ($ctrl) { $ctrl.Visibility = 'Collapsed' }
    }
    $page = Get-Ui $Name
    if ($page) { $page.Visibility = 'Visible' }
    $script:ActiveNav = $Name
    if ($Name -ne 'PageInsights') { Set-ActiveNav $Name }
    else { Set-ActiveNav 'PageDashboard' }
}

function Update-SelectionCount {
    $n = @($script:Catalog | Where-Object { $_.Selected }).Count
    $ctrl = Get-Ui 'TxtSelectionCount'
    if ($ctrl) { $ctrl.Text = "Выбрано: $n" }
}

function Update-DashboardStats {
    $all = @($script:Catalog)
    (Get-Ui 'StatTotal').Text = $all.Count.ToString()
    (Get-Ui 'StatCond').Text = @($all | Where-Object { $_.SupportStatus -in @('CONDITIONAL', 'NOT_AVAILABLE', 'MANUAL') }).Count.ToString()
    if ($script:LastBatch) {
        (Get-Ui 'StatOk').Text = [string]$script:LastBatch.Generated
        (Get-Ui 'StatFail').Text = [string]$script:LastBatch.Failed
        (Get-Ui 'StatSkip').Text = [string]$script:LastBatch.Skipped
        (Get-Ui 'StatRbFail').Text = [string]$script:LastBatch.RollbackFailed
    }
    else {
        (Get-Ui 'StatOk').Text = '0'
        (Get-Ui 'StatFail').Text = '0'
        (Get-Ui 'StatSkip').Text = '0'
        (Get-Ui 'StatRbFail').Text = '0'
    }
    Update-SelectionCount
}

function Get-SetupHowto {
    param($Event)
    $parts = [System.Collections.Generic.List[string]]::new()
    if ($Event.AvailabilityNote) { [void]$parts.Add([string]$Event.AvailabilityNote) }

    switch ([string]$Event.ComponentDependency) {
        'Sysmon' {
            [void]$parts.Add('Установите Sysmon (Microsoft Sysinternals), запустите службу и включите нужные Event ID в sysmonconfig.')
        }
        'MsiInstaller' {
            [void]$parts.Add('Положите тестовый пакет в Assets\LdaTest.msi и запускайте от администратора.')
        }
        'ADDS' {
            [void]$parts.Add('Нужен ПК в домене Active Directory и галочка «Разрешаю операции AD» на экране запуска.')
        }
        'RDP' {
            [void]$parts.Add('Включите службу TermService / Remote Desktop.')
        }
    }

    $audits = @($Event.AuditPolicy | Where-Object { $_ })
    if (@($audits).Count -gt 0) {
        [void]$parts.Add(('Включите Advanced Audit: {0} (LDA делает это сама при запуске от Admin).' -f ($audits -join ', ')))
    }

    switch ([string]$Event.SupportStatus) {
        'MANUAL' {
            [void]$parts.Add('Автогенерация небезопасна или невозможна — выполните шаги из «План действий» вручную и проверьте Event Log.')
        }
        'CONDITIONAL' {
            [void]$parts.Add('Событие условное: выполните требования ниже, затем перезапустите проверку.')
        }
        'NOT_AVAILABLE' {
            [void]$parts.Add('На этой системе компонент/канал недоступен — установите зависимость и нажмите «Обновить каталог».')
        }
        'UNSUPPORTED' {
            [void]$parts.Add('Автогенерация запрещена политикой безопасности инструмента.')
        }
    }

    if ($Event.Limitations) { [void]$parts.Add([string]$Event.Limitations) }
    if ($Event.PlannedActions) { [void]$parts.Add(('План: {0}' -f $Event.PlannedActions)) }
    if ($Event.Requirements -and @($Event.Requirements).Count -gt 0) {
        [void]$parts.Add(('Требования: {0}' -f ($Event.Requirements -join '; ')))
    }

    if ($parts.Count -eq 0) { return 'Дополнительных действий не требуется.' }
    return (($parts | Select-Object -Unique) -join ' · ')
}

function Get-ProblemText {
    param($Event)
    if ($Event.AvailabilityNote) { return [string]$Event.AvailabilityNote }
    switch ([string]$Event.SupportStatus) {
        'CONDITIONAL' { return 'Нужны условия окружения' }
        'NOT_AVAILABLE' { return 'Компонент недоступен' }
        'MANUAL' { return 'Только ручная проверка' }
        'UNSUPPORTED' { return 'Автогенерация запрещена' }
        'TIMEOUT' { return 'Событие не появилось в журнале вовремя' }
        'FAILED' { return 'Ошибка генерации/проверки' }
        'SKIPPED' { return 'Пропущено' }
        'MANUAL_REQUIRED' { return 'Нужны ручные шаги' }
        'GENERATED' { return 'Ок' }
        default { return [string]$Event.SupportStatus }
    }
}

function Show-StatInsights {
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Total', 'Ok', 'Fail', 'Setup', 'Skip', 'RbFail')]
        [string]$Kind
    )

    $rows = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    $keys = [System.Collections.Generic.List[string]]::new()
    $title = ''
    $subtitle = ''
    $howtoBlocks = [System.Collections.Generic.List[string]]::new()

    switch ($Kind) {
        'Total' {
            $title = 'Весь каталог событий'
            $subtitle = 'Полный список. Выберите нужные в каталоге и запустите проверку.'
            [void]$howtoBlocks.Add('Отфильтруйте по журналу (Security / Application / Sysmon) и статусу «Можно запускать». Для демо нажмите «Выбрать безопасные (4688, 4720)».')
            foreach ($e in @($script:Catalog)) {
                $rows.Add([pscustomobject]@{
                        CatalogKey = $e.CatalogKey; EventId = $e.EventId; NameRu = $e.NameRu
                        StatusRu = $(if ($e.SupportStatusRu) { $e.SupportStatusRu } else { $e.SupportStatus })
                        Problem  = (Get-ProblemText $e); Howto = (Get-SetupHowto $e)
                    })
                [void]$keys.Add($e.CatalogKey)
            }
        }
        'Setup' {
            $title = 'Нужна настройка — что не готово'
            $subtitle = 'События CONDITIONAL / NOT_AVAILABLE / MANUAL: чего не хватает и как включить.'
            $items = @($script:Catalog | Where-Object { $_.SupportStatus -in @('CONDITIONAL', 'NOT_AVAILABLE', 'MANUAL') })
            $byDep = $items | Group-Object {
                if ($_.ComponentDependency) { $_.ComponentDependency }
                elseif ($_.Channel -eq 'Application') { 'Application' }
                elseif ($_.Channel -like '*Sysmon*') { 'Sysmon' }
                else { 'Прочее' }
            }
            foreach ($g in @($byDep)) {
                $fix = switch ($g.Name) {
                    'Sysmon' { 'Установите Sysmon и конфиг с нужными Event ID, затем «Обновить каталог».' }
                    'MsiInstaller' { 'Добавьте Assets\LdaTest.msi.' }
                    'ADDS' { 'Нужен домен + согласие AD на экране запуска.' }
                    'RDP' { 'Включите Remote Desktop / TermService.' }
                    'Application' { 'Часть Application-событий только ручные (краш/WER); тестовая запись Application:1 доступна сразу.' }
                    default { 'Смотрите колонку «Как настроить» по каждой строке.' }
                }
                [void]$howtoBlocks.Add(('{0}: {1} шт. — {2}' -f $g.Name, @($g.Group).Count, $fix))
            }
            if (@($howtoBlocks).Count -eq 0) { [void]$howtoBlocks.Add('Всё настроено — условных событий нет.') }
            foreach ($e in $items) {
                $rows.Add([pscustomobject]@{
                        CatalogKey = $e.CatalogKey; EventId = $e.EventId; NameRu = $e.NameRu
                        StatusRu = $(if ($e.SupportStatusRu) { $e.SupportStatusRu } else { $e.SupportStatus })
                        Problem  = (Get-ProblemText $e); Howto = (Get-SetupHowto $e)
                    })
                [void]$keys.Add($e.CatalogKey)
            }
        }
        'Ok' {
            $title = 'Успешно в последнем запуске'
            $subtitle = 'События со статусом GENERATED.'
            [void]$howtoBlocks.Add('Эти проверки уже подтверждены в Event Log. Можно повторить запуск из каталога.')
            if ($script:LastBatch) {
                foreach ($r in @($script:LastBatch.Results | Where-Object { $_.GenerationStatus -eq 'GENERATED' })) {
                    $cat = @($script:Catalog | Where-Object { $_.CatalogKey -eq $r.CatalogKey } | Select-Object -First 1)
                    $name = if ($cat) { $cat.NameRu } else { $r.CatalogKey }
                    $rows.Add([pscustomobject]@{
                            CatalogKey = $r.CatalogKey; EventId = $r.EventId; NameRu = $name
                            StatusRu = 'Успех'; Problem = 'Ок'
                            Howto = $(if ($r.Message) { [string]$r.Message } else { "RecordId=$($r.EventRecordID)" })
                        })
                    [void]$keys.Add($r.CatalogKey)
                }
            }
            if ($rows.Count -eq 0) { [void]$howtoBlocks.Add('Пока нет успехов — запустите безопасные 4688/4720.') }
        }
        'Fail' {
            $title = 'Ошибки и таймауты'
            $subtitle = 'Не удалось подтвердить событие в журнале или генерация упала.'
            [void]$howtoBlocks.Add('Частые причины: журнал Security был Full+Retain; аудит Process Creation выключен; нет прав Admin; Sysmon не стоит. Запустите снова от администратора.')
            if ($script:LastBatch) {
                foreach ($r in @($script:LastBatch.Results | Where-Object { $_.GenerationStatus -in @('FAILED', 'TIMEOUT') })) {
                    $cat = @($script:Catalog | Where-Object { $_.CatalogKey -eq $r.CatalogKey } | Select-Object -First 1)
                    $name = if ($cat) { $cat.NameRu } else { $r.CatalogKey }
                    $howto = if ($cat) { Get-SetupHowto $cat } else { [string]$r.Message }
                    $rows.Add([pscustomobject]@{
                            CatalogKey = $r.CatalogKey; EventId = $r.EventId; NameRu = $name
                            StatusRu = (Get-GenerationStatusRu $r.GenerationStatus)
                            Problem  = $(if ($r.Message) { [string]$r.Message } else { $r.GenerationStatus })
                            Howto    = $howto
                        })
                    [void]$keys.Add($r.CatalogKey)
                }
            }
            if ($rows.Count -eq 0) { [void]$howtoBlocks.Add('Ошибок в последнем запуске нет.') }
        }
        'Skip' {
            $title = 'Пропущенные события'
            $subtitle = 'SKIPPED / MANUAL_REQUIRED в последнем запуске.'
            [void]$howtoBlocks.Add('Обычно не хватает компонента (Sysmon/MSI) или событие только ручное. Смотрите «Как настроить».')
            if ($script:LastBatch) {
                foreach ($r in @($script:LastBatch.Results | Where-Object { $_.GenerationStatus -in @('SKIPPED', 'MANUAL_REQUIRED') })) {
                    $cat = @($script:Catalog | Where-Object { $_.CatalogKey -eq $r.CatalogKey } | Select-Object -First 1)
                    $name = if ($cat) { $cat.NameRu } else { $r.CatalogKey }
                    $howto = if ($cat) { Get-SetupHowto $cat } else { [string]$r.Message }
                    $rows.Add([pscustomobject]@{
                            CatalogKey = $r.CatalogKey; EventId = $r.EventId; NameRu = $name
                            StatusRu = (Get-GenerationStatusRu $r.GenerationStatus)
                            Problem  = $(if ($r.Message) { [string]$r.Message } else { 'Пропущено' })
                            Howto    = $howto
                        })
                    [void]$keys.Add($r.CatalogKey)
                }
            }
            if ($rows.Count -eq 0) { [void]$howtoBlocks.Add('Пропусков нет.') }
        }
        'RbFail' {
            $title = 'Ошибки отката'
            $subtitle = 'Временные объекты могли остаться в системе.'
            [void]$howtoBlocks.Add('Проверьте пользователей/группы/задачи с префиксом LDA_/Lda_ и удалите вручную при необходимости. Затем повторите запуск.')
            if ($script:LastBatch) {
                foreach ($r in @($script:LastBatch.Results | Where-Object { $_.RollbackStatus -eq 'ROLLBACK_FAILED' })) {
                    $cat = @($script:Catalog | Where-Object { $_.CatalogKey -eq $r.CatalogKey } | Select-Object -First 1)
                    $name = if ($cat) { $cat.NameRu } else { $r.CatalogKey }
                    $rows.Add([pscustomobject]@{
                            CatalogKey = $r.CatalogKey; EventId = $r.EventId; NameRu = $name
                            StatusRu = 'Ошибка отката'
                            Problem  = $(if ($r.Message) { [string]$r.Message } else { 'Rollback failed' })
                            Howto    = 'Удалите временный объект вручную или выполните Recovery из State\executions.'
                        })
                    [void]$keys.Add($r.CatalogKey)
                }
            }
            if ($rows.Count -eq 0) { [void]$howtoBlocks.Add('Ошибок отката нет.') }
        }
    }

    $script:InsightKeys = @($keys)
    (Get-Ui 'TxtInsightsTitle').Text = $title
    (Get-Ui 'TxtInsightsSubtitle').Text = "$subtitle  ·  строк: $($rows.Count)"
    (Get-Ui 'TxtInsightsHowto').Text = ($howtoBlocks -join "`r`n")
    (Get-Ui 'GridInsights').ItemsSource = $rows
    Show-Page 'PageInsights'
}

function Select-InsightEventsInCatalog {
    if (-not $script:InsightKeys -or @($script:InsightKeys).Count -eq 0) {
        [System.Windows.MessageBox]::Show('Нет элементов для выбора.', (Get-BrandTitle)) | Out-Null
        return
    }
    $set = @{}
    foreach ($k in @($script:InsightKeys)) { $set[$k] = $true }
    foreach ($e in $script:Catalog) {
        $e.Selected = $set.ContainsKey([string]$e.CatalogKey)
    }
    # Clear restrictive filters so selection is visible
    (Get-Ui 'TxtSearchId').Text = ''
    (Get-Ui 'TxtSearchName').Text = ''
    foreach ($name in @('CmbProvider', 'CmbChannel', 'CmbCategory', 'CmbStatus')) {
        $cmb = Get-Ui $name
        if ($cmb -and $cmb.Items.Count -gt 0) { $cmb.SelectedIndex = 0 }
    }
    Apply-CatalogFilter
    Update-SelectionCount
    (Get-Ui 'GridCatalog').Items.Refresh()
    Show-Page 'PageCatalog'
    (Get-Ui 'TxtStatusBar').Text = "Выбрано из подсказки: $(@($script:Catalog | Where-Object { $_.Selected }).Count)"
}

function Load-CatalogData {
    $script:Catalog.Clear()
    $items = @(Get-LdaEventCatalog -Reload)
    $null = Update-LdaCatalogAvailability
    foreach ($i in $items) { $script:Catalog.Add($i) }
    Apply-CatalogFilter
    Update-DashboardStats

    $providers = @($items.Provider | Sort-Object -Unique)
    $channels = @($items.Channel | Sort-Object -Unique)
    $categories = @($items.Category | Sort-Object -Unique)
    $statuses = @($items.SupportStatus | Sort-Object -Unique)

    foreach ($pair in @(
            @{ C = 'CmbProvider'; Items = $providers },
            @{ C = 'CmbChannel'; Items = $channels },
            @{ C = 'CmbCategory'; Items = $categories },
            @{ C = 'CmbStatus'; Items = $statuses }
        )) {
        $cmb = Get-Ui $pair.C
        $cmb.Items.Clear()
        [void]$cmb.Items.Add('(все)')
        foreach ($x in $pair.Items) { [void]$cmb.Items.Add($x) }
        $cmb.SelectedIndex = 0
    }
}

function Apply-CatalogFilter {
    $idq = (Get-Ui 'TxtSearchId').Text
    $nq = (Get-Ui 'TxtSearchName').Text
    $prov = (Get-Ui 'CmbProvider').SelectedItem
    $chan = (Get-Ui 'CmbChannel').SelectedItem
    $cat = (Get-Ui 'CmbCategory').SelectedItem
    $st = (Get-Ui 'CmbStatus').SelectedItem

    $script:Visible.Clear()
    foreach ($e in $script:Catalog) {
        if ($idq -and ($e.EventId.ToString() -notlike "*$idq*")) { continue }
        if ($nq) {
            $l = $nq.ToLowerInvariant()
            if (-not ($e.Name.ToLowerInvariant().Contains($l) -or $e.NameRu.ToLowerInvariant().Contains($l))) { continue }
        }
        if ($prov -and $prov -ne '(все)' -and $e.Provider -ne $prov) { continue }
        if ($chan -and $chan -ne '(все)' -and $e.Channel -ne $chan) { continue }
        if ($cat -and $cat -ne '(все)' -and $e.Category -ne $cat) { continue }
        if ($st -and $st -ne '(все)' -and $e.SupportStatus -ne $st) { continue }
        $script:Visible.Add($e)
    }
    (Get-Ui 'GridCatalog').ItemsSource = $null
    (Get-Ui 'GridCatalog').ItemsSource = $script:Visible
    Update-SelectionCount
}

function Show-EventDetails($item) {
    if (-not $item) { return }
    (Get-Ui 'DetCatalogKey').Text = "$($item.EventId) — $($item.NameRu)"
    $statusHint = switch ($item.SupportStatus) {
        'SUPPORTED' { 'Можно запускать автоматически.' }
        'CONDITIONAL' { 'Нужны дополнительные условия — читайте ограничения.' }
        'MANUAL' { 'Только вручную / по инструкции.' }
        'UNSUPPORTED' { 'Безопасная автогенерация запрещена.' }
        'NOT_AVAILABLE' { 'На этой системе компонент недоступен.' }
        default { '' }
    }
    $lines = @(
        "Ключ: $($item.CatalogKey)",
        "Название (EN): $($item.Name)",
        "Provider: $($item.Provider)",
        "Channel: $($item.Channel)",
        "Категория: $($item.Category)",
        "",
        "Статус: $($item.SupportStatus) — $statusHint",
        "Откат: $($item.Rollback)",
        "Метод: $($item.GenerationMethod)",
        "",
        "Что будет сделано:",
        $item.PlannedActions,
        "",
        "Требования: $($item.Requirements -join '; ')",
        "Audit Policy: $($item.AuditPolicy -join '; ')",
        "Зависимость: $(if ($item.ComponentDependency) { $item.ComponentDependency } else { 'нет' })",
        "Ограничения: $(if ($item.Limitations) { $item.Limitations } else { 'нет' })",
        "Подтверждение: $(if ($item.RequiresConfirmation) { 'да' } else { 'нет' })",
        "Доступность: $(if ($item.AvailabilityNote) { $item.AvailabilityNote } else { 'OK' })"
    )
    (Get-Ui 'DetBody').Text = $lines -join "`r`n"
}

function Load-SettingsUi {
    $s = Get-LdaSettings
    (Get-Ui 'TxtTimeout').Text = [string]$s.verifier.timeoutSeconds
    (Get-Ui 'TxtPoll').Text = [string]$s.verifier.pollIntervalMs
    (Get-Ui 'ChkRollback').IsChecked = [bool]$s.rollback.enabled
    (Get-Ui 'ChkDomainMode').IsChecked = [bool]$s.domain.enabled
    (Get-Ui 'TxtTestOu').Text = [string]$s.domain.testOuDn
    (Get-Ui 'TxtPrefix').Text = [string]$s.testObjects.namePrefix
    (Get-Ui 'TxtUpdateUrl').Text = [string]$s.updates.updateUrl
    $parallel = $true
    try {
        if ($s.execution.PSObject.Properties['parallelEnabled']) {
            $parallel = [bool]$s.execution.parallelEnabled
        }
    }
    catch { }
    $chk = Get-Ui 'ChkParallel'
    if ($chk) { $chk.IsChecked = $parallel }
}

function Save-SettingsUi {
    $s = Get-LdaSettings -Reload
    $s.verifier.timeoutSeconds = [int](Get-Ui 'TxtTimeout').Text
    $s.verifier.pollIntervalMs = [int](Get-Ui 'TxtPoll').Text
    $s.rollback.enabled = [bool](Get-Ui 'ChkRollback').IsChecked
    $s.domain.enabled = [bool](Get-Ui 'ChkDomainMode').IsChecked
    $s.domain.testOuDn = (Get-Ui 'TxtTestOu').Text
    $s.testObjects.namePrefix = (Get-Ui 'TxtPrefix').Text
    $s.updates.updateUrl = ((Get-Ui 'TxtUpdateUrl').Text).Trim()
    $chk = Get-Ui 'ChkParallel'
    if ($chk -and $s.execution) {
        $s.execution.parallelEnabled = [bool]$chk.IsChecked
        if ([bool]$chk.IsChecked) { $s.execution.maxParallel = 3 } else { $s.execution.maxParallel = 1 }
    }
    Save-LdaSettings -Settings $s
    [System.Windows.MessageBox]::Show('Настройки сохранены.', (Get-BrandTitle)) | Out-Null
}

function Select-SafeDemoEvents {
    foreach ($e in $script:Catalog) { $e.Selected = $false }
    foreach ($e in $script:Catalog) {
        if ($e.EventId -in 4688, 4720 -and $e.SupportStatus -eq 'SUPPORTED') {
            $e.Selected = $true
        }
    }
    Apply-CatalogFilter
    Update-SelectionCount
    (Get-Ui 'GridCatalog').Items.Refresh()
    (Get-Ui 'TxtStatusBar').Text = 'Выбраны безопасные демо-события: 4688, 4720'
}

function Update-ResultRow {
    param($Info)
    if (-not $Info) { return }
    $key = [string]$Info.CatalogKey
    if (-not $key -and $Info.Result -and $Info.Result.PSObject.Properties['CatalogKey']) {
        $key = [string]$Info.Result.CatalogKey
    }
    if (-not $key) { return }

    $idx = -1
    for ($i = 0; $i -lt $script:Results.Count; $i++) {
        if ($script:Results[$i].CatalogKey -eq $key) { $idx = $i; break }
    }

    $old = if ($idx -ge 0) { $script:Results[$idx] } else { $null }
    $status = if ($old) { [string]$old.GenerationStatus } else { 'PENDING' }
    $message = if ($old) { [string]$old.Message } else { 'В очереди' }
    $rb = if ($old) { [string]$old.RollbackStatus } else { '' }
    $rid = if ($old) { $old.EventRecordID } else { $null }
    $eventId = if ($old) { $old.EventId } else { $Info.EventId }
    $provider = if ($old) { $old.Provider } else { $Info.Provider }
    $channel = if ($old) { $old.Channel } else { $Info.Channel }
    $nameRu = if ($old -and $old.PSObject.Properties['NameRu']) { [string]$old.NameRu } else { '' }

    if ($Info.Status) { $status = [string]$Info.Status }
    if ($Info.Message) { $message = [string]$Info.Message }
    if ($Info.EventId) { $eventId = $Info.EventId }
    if ($Info.Provider) { $provider = [string]$Info.Provider }
    if ($Info.Channel) { $channel = [string]$Info.Channel }
    if ($Info.NameRu) { $nameRu = [string]$Info.NameRu }

    if ($Info.Result) {
        $r = $Info.Result
        if ($r.PSObject.Properties['GenerationStatus'] -and $r.GenerationStatus) { $status = [string]$r.GenerationStatus }
        if ($r.PSObject.Properties['RollbackStatus']) { $rb = [string]$r.RollbackStatus }
        if ($r.PSObject.Properties['EventRecordID']) { $rid = $r.EventRecordID }
        if ($r.PSObject.Properties['Message'] -and $r.Message) { $message = [string]$r.Message }
        if ($r.PSObject.Properties['Provider'] -and $r.Provider) { $provider = [string]$r.Provider }
        if ($r.PSObject.Properties['EventId']) { $eventId = $r.EventId }
        if ($r.PSObject.Properties['Channel'] -and $r.Channel) { $channel = [string]$r.Channel }
    }

    if (-not $nameRu) {
        $cat = @($script:Catalog | Where-Object { $_.CatalogKey -eq $key } | Select-Object -First 1)
        if ($cat) { $nameRu = [string]$cat.NameRu }
    }

    $newRow = [pscustomobject]@{
        CatalogKey          = $key
        EventId             = $eventId
        NameRu              = $nameRu
        Provider            = $provider
        Channel             = $channel
        ChannelShort        = (Get-ChannelShort $channel)
        GenerationStatus    = $status
        GenerationStatusRu  = (Get-GenerationStatusRu $status)
        RollbackStatus      = $rb
        RollbackStatusRu    = (Get-RollbackStatusRu $rb)
        EventRecordID       = $rid
        Message             = $message
    }

    # Replace item — WPF DataGrid does not refresh mutated PSCustomObject properties
    if ($idx -ge 0) {
        $script:Results.RemoveAt($idx)
        $script:Results.Insert($idx, $newRow)
    }
    else {
        $script:Results.Add($newRow)
    }
}

function Start-LdaGuiBatch {
    param([object[]]$Events)
    if (-not $Events -or $Events.Count -eq 0) {
        [System.Windows.MessageBox]::Show("Сначала отметьте события в каталоге галочкой.`nИли нажмите «Выбрать безопасные» на главной.", (Get-BrandTitle)) | Out-Null
        Show-Page 'PageCatalog'
        return
    }

    if (@($Events).Count -gt 15) {
        $ans = [System.Windows.MessageBox]::Show(
            "Выбрано $(@($Events).Count) событий. Полный прогон может занять много времени (до ~1 мин на событие).`n`nПродолжить? Рекомендуется сначала 1–3 события (кнопка «Выбрать безопасные»).",
            (Get-BrandTitle 'много событий'),
            [System.Windows.MessageBoxButton]::YesNo,
            [System.Windows.MessageBoxImage]::Warning
        )
        if ($ans -ne [System.Windows.MessageBoxResult]::Yes) { return }
    }

    $needConfirm = @($Events | Where-Object { $_.RequiresConfirmation -or $_.Rollback -eq 'IRREVERSIBLE' -or $_.SupportStatus -eq 'UNSUPPORTED' })
    $confirm = [bool](Get-Ui 'ChkConfirm').IsChecked
    if ($needConfirm.Count -gt 0 -and -not $confirm) {
        $keys = ($needConfirm | ForEach-Object { $_.CatalogKey }) -join "`n"
        $msg = "Среди выбранных есть события, требующие подтверждения:`n`n$keys`n`nОтметьте флажок подтверждения или уберите их из выбора."
        [System.Windows.MessageBox]::Show($msg, (Get-BrandTitle 'нужно подтверждение')) | Out-Null
        return
    }

    # Apply parallel preference before background runspace loads settings
    try {
        $s = Get-LdaSettings -Reload
        $useParallel = $true
        $chkP = Get-Ui 'ChkParallel'
        if ($chkP) { $useParallel = [bool]$chkP.IsChecked }
        if (-not $s.execution.PSObject.Properties['maxParallel']) {
            $s.execution | Add-Member -NotePropertyName maxParallel -NotePropertyValue 3 -Force
        }
        if (-not $s.execution.PSObject.Properties['parallelEnabled']) {
            $s.execution | Add-Member -NotePropertyName parallelEnabled -NotePropertyValue $true -Force
        }
        $s.execution.parallelEnabled = $useParallel
        $s.execution.maxParallel = $(if ($useParallel) { 3 } else { 1 })
        Save-LdaSettings -Settings $s
    }
    catch { }

    $script:Cancel.CancelRequested = $false
    $script:Results.Clear()
    foreach ($e in $Events) {
        $ch = [string]$e.Channel
        $script:Results.Add([pscustomobject]@{
                CatalogKey         = $e.CatalogKey
                EventId            = $e.EventId
                NameRu             = $(if ($e.PSObject.Properties['NameRu']) { [string]$e.NameRu } else { '' })
                Provider           = $e.Provider
                Channel            = $ch
                ChannelShort       = (Get-ChannelShort $ch)
                GenerationStatus   = 'PENDING'
                GenerationStatusRu = (Get-GenerationStatusRu 'PENDING')
                RollbackStatus     = ''
                RollbackStatusRu   = ''
                EventRecordID      = $null
                Message            = 'В очереди'
            })
    }
    (Get-Ui 'GridResults').ItemsSource = $null
    (Get-Ui 'GridResults').ItemsSource = $script:Results
    (Get-Ui 'BtnRunSelected').IsEnabled = $false
    (Get-Ui 'BtnRunFiltered').IsEnabled = $false
    (Get-Ui 'TxtRunStatus').Text = 'Выполнение...'
    (Get-Ui 'TxtExecCurrent').Text = "Очередь: $(@($Events).Count) событий. Текущее: $($Events[0].CatalogKey)"
    (Get-Ui 'ProgressMain').Value = 0
    (Get-Ui 'ProgressExec').Value = 0
    (Get-Ui 'ProgressMain').IsIndeterminate = $false
    (Get-Ui 'ProgressExec').IsIndeterminate = $false
    Show-Page 'PageExecution'

    $domainConsent = [bool](Get-Ui 'ChkDomain').IsChecked
    $queue = [System.Collections.ArrayList]::Synchronized([System.Collections.ArrayList]::new())
    $sync = [hashtable]::Synchronized(@{
            Queue = $queue
            Done  = $false
            Batch = $null
            Error = $null
        })

    # Must be script-scoped: DispatcherTimer tick cannot see function locals after return
    if ($script:GuiRun -and $script:GuiRun.Timer) {
        try { $script:GuiRun.Timer.Stop() } catch { }
    }

    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'MTA'
    $rs.Open()
    $ps = [powershell]::Create()
    $ps.Runspace = $rs

    $root = Get-LdaRoot
    [void]$ps.AddScript({
            param($Root, $EventList, $Cancel, $Confirm, $DomainConsent, $Sync)
            Set-Location $Root
            $mods = @(
                'Core', 'EventCatalog', 'EventVerifier', 'AuditManager', 'RollbackManager',
                'ADManager', 'SystemManager', 'EventGenerator', 'ExecutionManager', 'ReportManager', 'UpdateManager'
            )
            foreach ($m in $mods) { Import-Module (Join-Path $Root "Modules\$m.psm1") -Force | Out-Null }
            Initialize-LdaEnvironment -RootPath $Root | Out-Null
            $null = Import-LdaGenerators
            $cb = {
                param($info)
                [void]$Sync.Queue.Add($info)
            }
            try {
                $Sync.Batch = Start-LdaBatchExecution -Events $EventList -Cancel $Cancel -ProgressCallback $cb -ConfirmIrreversible:$Confirm -DomainConsent:$DomainConsent
            }
            catch { $Sync.Error = $_.Exception.Message }
            finally { $Sync.Done = $true }
        }).AddArgument($root).AddArgument(@($Events)).AddArgument($script:Cancel).AddArgument($confirm).AddArgument($domainConsent).AddArgument($sync)

    $handle = $ps.BeginInvoke()
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(250)

    $script:GuiRun = @{
        Sync   = $sync
        PS     = $ps
        RS     = $rs
        Handle = $handle
        Timer  = $timer
    }

    $timer.Add_Tick({
            $run = $script:GuiRun
            if (-not $run -or -not $run.Sync) { return }
            $s = $run.Sync
            while ($s.Queue.Count -gt 0) {
                $p = $null
                try {
                    $p = $s.Queue[0]
                    $s.Queue.RemoveAt(0)
                }
                catch { break }
                if (-not $p) { break }
                Update-ResultRow -Info $p
                $text = if ($p.Index -and $p.Total) {
                    "[$($p.Index)/$($p.Total)] Event $($p.EventId) · $($p.CatalogKey) · $($p.Status)"
                }
                else {
                    "$($p.CatalogKey) · $($p.Stage)/$($p.Status)"
                }
                if ($p.Message) { $text = "$text — $($p.Message)" }
                (Get-Ui 'TxtExecCurrent').Text = $text
                (Get-Ui 'TxtRunStatus').Text = $text
                (Get-Ui 'TxtStatusBar').Text = $text
                if ($p.Total -and $p.Index) {
                    $pct = [math]::Max(1, [math]::Round(100.0 * $p.Index / [double]$p.Total))
                    (Get-Ui 'ProgressMain').Value = [math]::Min(100, $pct)
                    (Get-Ui 'ProgressExec').Value = [math]::Min(100, $pct)
                }
            }
            if ($s.Done) {
                $run.Timer.Stop()
                try { $run.PS.EndInvoke($run.Handle) } catch { }
                try { $run.PS.Dispose() } catch { }
                try { $run.RS.Dispose() } catch { }
                (Get-Ui 'BtnRunSelected').IsEnabled = $true
                (Get-Ui 'BtnRunFiltered').IsEnabled = $true
                if ($s.Error) {
                    if ($env:BURMALDA_GUI_AUTODEMO -ne '1') {
                        [System.Windows.MessageBox]::Show("Ошибка выполнения:`n$($s.Error)", (Get-BrandTitle)) | Out-Null
                    }
                    (Get-Ui 'TxtRunStatus').Text = 'Ошибка'
                    (Get-Ui 'ProgressMain').Value = 0
                    (Get-Ui 'ProgressExec').Value = 0
                    if ($env:BURMALDA_GUI_AUTODEMO -eq '1') {
                        $out = $env:BURMALDA_GUI_RESULT
                        if (-not $out) { $out = Join-Path $env:TEMP 'lda_gui_autodemo.json' }
                        $payload = [ordered]@{ Ok = $false; Error = [string]$s.Error; FinishedAt = (Get-Date).ToString('o') }
                        [System.IO.File]::WriteAllText($out, ($payload | ConvertTo-Json -Depth 5), [System.Text.UTF8Encoding]::new($false))
                        $window.Close()
                    }
                }
                elseif ($s.Batch) {
                    $script:LastBatch = $s.Batch
                    foreach ($r in @($s.Batch.Results)) {
                        Update-ResultRow -Info @{
                            CatalogKey = $(if ($r.PSObject.Properties['CatalogKey']) { $r.CatalogKey } else { $null })
                            EventId    = $(if ($r.PSObject.Properties['EventId']) { $r.EventId } else { $null })
                            Provider   = $(if ($r.PSObject.Properties['Provider']) { $r.Provider } else { $null })
                            Status     = $(if ($r.PSObject.Properties['GenerationStatus']) { $r.GenerationStatus } else { $null })
                            Message    = $(if ($r.PSObject.Properties['Message']) { $r.Message } else { $null })
                            Result     = $r
                        }
                    }
                    Update-DashboardStats
                    $msg = "Готово: успешно $($s.Batch.Generated), ошибок $($s.Batch.Failed), пропущено $($s.Batch.Skipped)"
                    (Get-Ui 'TxtRunStatus').Text = $msg
                    (Get-Ui 'TxtExecCurrent').Text = $msg
                    (Get-Ui 'ProgressMain').Value = 100
                    (Get-Ui 'ProgressExec').Value = 100
                    if ($s.Batch.ReportDirectory) {
                        (Get-Ui 'TxtStatusBar').Text = "Отчёт сохранён: $($s.Batch.ReportDirectory)"
                    }
                    if ($env:BURMALDA_GUI_AUTODEMO -eq '1') {
                        $out = $env:BURMALDA_GUI_RESULT
                        if (-not $out) { $out = Join-Path $env:TEMP 'lda_gui_autodemo.json' }
                        $ok = ($s.Batch.Generated -ge 2 -and $s.Batch.Failed -eq 0)
                        $payload = [ordered]@{
                            Ok         = [bool]$ok
                            Generated  = $s.Batch.Generated
                            Failed     = $s.Batch.Failed
                            Skipped    = $s.Batch.Skipped
                            Results    = @($s.Batch.Results | ForEach-Object {
                                    [ordered]@{
                                        CatalogKey       = $_.CatalogKey
                                        EventId          = $_.EventId
                                        GenerationStatus = $_.GenerationStatus
                                        EventRecordID    = $_.EventRecordID
                                        Message          = $_.Message
                                    }
                                })
                            FinishedAt = (Get-Date).ToString('o')
                        }
                        [System.IO.File]::WriteAllText($out, ($payload | ConvertTo-Json -Depth 8), [System.Text.UTF8Encoding]::new($false))
                        $window.Close()
                    }
                    else {
                        [System.Windows.MessageBox]::Show($msg, (Get-BrandTitle 'результат')) | Out-Null
                    }
                }
                $script:GuiRun = $null
            }
        })
    $timer.Start()
}

function Refresh-Reports {
    $list = Get-Ui 'ListReports'
    $list.Items.Clear()
    $items = @(Get-LdaReportHistory)
    if ($items.Count -eq 0) {
        [void]$list.Items.Add('Пока нет отчётов. Запустите генерацию — они появятся здесь.')
        return
    }
    foreach ($r in $items) {
        $sum = if ($r.Summary) { "OK=$($r.Summary.Generated) Fail=$($r.Summary.Failed)" } else { '' }
        [void]$list.Items.Add("$($r.Name)   $sum   [$($r.Path)]")
    }
}

function Set-ThemeLight {
    $window.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#F8FAFC')
    $window.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#0F172A')
}

function Set-ThemeDark {
    $window.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#0F1419')
    $window.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#E8EEF7')
}

# Navigation
(Get-Ui 'NavDashboard').Add_Click({ Show-Page 'PageDashboard' })
(Get-Ui 'NavCatalog').Add_Click({ Show-Page 'PageCatalog' })
(Get-Ui 'NavDetails').Add_Click({ Show-Page 'PageDetails' })
(Get-Ui 'NavExecution').Add_Click({ Show-Page 'PageExecution' })
(Get-Ui 'NavSettings').Add_Click({ Show-Page 'PageSettings'; Load-SettingsUi })
(Get-Ui 'NavReports').Add_Click({ Show-Page 'PageReports'; Refresh-Reports })

# Quick start
(Get-Ui 'BtnQuickCatalog').Add_Click({ Show-Page 'PageCatalog' })
(Get-Ui 'BtnQuickSafe').Add_Click({ Select-SafeDemoEvents; Show-Page 'PageCatalog' })
(Get-Ui 'BtnQuickRun').Add_Click({ Show-Page 'PageExecution' })
(Get-Ui 'BtnDetailsToRun').Add_Click({ Show-Page 'PageExecution' })

# Dashboard stat cards → drill-down
(Get-Ui 'CardStatTotal').Add_MouseLeftButtonUp({ Show-StatInsights -Kind Total })
(Get-Ui 'CardStatOk').Add_MouseLeftButtonUp({ Show-StatInsights -Kind Ok })
(Get-Ui 'CardStatFail').Add_MouseLeftButtonUp({ Show-StatInsights -Kind Fail })
(Get-Ui 'CardStatCond').Add_MouseLeftButtonUp({ Show-StatInsights -Kind Setup })
(Get-Ui 'CardStatSkip').Add_MouseLeftButtonUp({ Show-StatInsights -Kind Skip })
(Get-Ui 'CardStatRbFail').Add_MouseLeftButtonUp({ Show-StatInsights -Kind RbFail })

(Get-Ui 'BtnInsightsBack').Add_Click({ Show-Page 'PageDashboard' })
(Get-Ui 'BtnInsightsSelect').Add_Click({ Select-InsightEventsInCatalog })
(Get-Ui 'BtnInsightsOpenCatalog').Add_Click({ Show-Page 'PageCatalog' })
(Get-Ui 'BtnInsightsToRun').Add_Click({ Show-Page 'PageExecution' })
(Get-Ui 'GridInsights').Add_MouseDoubleClick({
        $item = (Get-Ui 'GridInsights').SelectedItem
        if (-not $item) { return }
        $cat = @($script:Catalog | Where-Object { $_.CatalogKey -eq $item.CatalogKey } | Select-Object -First 1)
        if ($cat) {
            Show-EventDetails $cat
            Show-Page 'PageDetails'
        }
    })

# Catalog
(Get-Ui 'BtnFilter').Add_Click({ Apply-CatalogFilter })
(Get-Ui 'BtnRefresh').Add_Click({ Load-CatalogData })
(Get-Ui 'BtnSelectAll').Add_Click({
        foreach ($e in $script:Visible) { $e.Selected = $true }
        (Get-Ui 'GridCatalog').Items.Refresh()
        Update-SelectionCount
    })
(Get-Ui 'BtnClearSel').Add_Click({
        foreach ($e in $script:Catalog) { $e.Selected = $false }
        (Get-Ui 'GridCatalog').Items.Refresh()
        Update-SelectionCount
    })
(Get-Ui 'BtnSelectSupported').Add_Click({
        foreach ($e in $script:Catalog) { $e.Selected = ($e.SupportStatus -eq 'SUPPORTED') }
        Apply-CatalogFilter
        (Get-Ui 'GridCatalog').Items.Refresh()
        Update-SelectionCount
    })

(Get-Ui 'TxtSearchId').Add_TextChanged({ Apply-CatalogFilter })
(Get-Ui 'TxtSearchName').Add_TextChanged({ Apply-CatalogFilter })
foreach ($name in @('CmbProvider', 'CmbChannel', 'CmbCategory', 'CmbStatus')) {
    (Get-Ui $name).Add_SelectionChanged({ Apply-CatalogFilter })
}

(Get-Ui 'GridCatalog').Add_SelectionChanged({
        $item = (Get-Ui 'GridCatalog').SelectedItem
        if ($item) { Show-EventDetails $item }
    })
(Get-Ui 'GridCatalog').Add_MouseDoubleClick({
        $item = (Get-Ui 'GridCatalog').SelectedItem
        if ($item) {
            Show-EventDetails $item
            Show-Page 'PageDetails'
        }
    })

function Export-LdaGuiTask {
    param([object[]]$Events)
    $list = @($Events)
    if (@($list).Count -eq 0) {
        [System.Windows.MessageBox]::Show('Выберите события в каталоге.', 'LDA', 'OK', 'Information') | Out-Null
        return
    }
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Title = 'Экспорт задачи LDA для клиента'
    $dlg.Filter = 'PowerShell script (*.ps1)|*.ps1'
    $dlg.FileName = ("LDA-Task-{0}.ps1" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
    $dlg.DefaultExt = '.ps1'
    if (-not $dlg.ShowDialog()) { return }
    try {
        $parallel = $false
        try { $parallel = [bool](Get-Ui 'ChkParallel').IsChecked } catch { }
        $confirm = $false
        try { $confirm = [bool](Get-Ui 'ChkConfirm').IsChecked } catch { }
        $domain = $false
        try { $domain = [bool](Get-Ui 'ChkDomain').IsChecked } catch { }
        $exported = Export-LdaTaskScript -Events $list -OutputPath $dlg.FileName `
            -IncludeParallel:$parallel -ConfirmIrreversible:$confirm -DomainConsent:$domain
        (Get-Ui 'TxtStatusBar').Text = "Задача экспортирована: $($exported.OutputPath) ($($exported.EventCount) соб.)"
        [System.Windows.MessageBox]::Show(
            "Готово.`n`nФайл: $($exported.OutputPath)`nСобытий: $($exported.EventCount)`nОткат: включён`n`nПередайте клиенту только этот .ps1 — архив LDA не нужен.",
            'LDA — экспорт задачи',
            'OK',
            'Information'
        ) | Out-Null
    }
    catch {
        [System.Windows.MessageBox]::Show("Ошибка экспорта: $($_.Exception.Message)", 'LDA', 'OK', 'Error') | Out-Null
    }
}

# Execution
(Get-Ui 'BtnRunSelected').Add_Click({
        Start-LdaGuiBatch -Events @($script:Catalog | Where-Object { $_.Selected })
    })
(Get-Ui 'BtnRunFiltered').Add_Click({
        Start-LdaGuiBatch -Events @($script:Visible)
    })
$btnExport = Get-Ui 'BtnExportTask'
if ($btnExport) {
    $btnExport.Add_Click({
            Export-LdaGuiTask -Events @($script:Catalog | Where-Object { $_.Selected })
        })
}
$btnExportRun = Get-Ui 'BtnExportTaskRun'
if ($btnExportRun) {
    $btnExportRun.Add_Click({
            Export-LdaGuiTask -Events @($script:Catalog | Where-Object { $_.Selected })
        })
}
(Get-Ui 'BtnCancel').Add_Click({
        $script:Cancel.CancelRequested = $true
        (Get-Ui 'TxtStatusBar').Text = 'Отмена запрошена — откат временных объектов продолжится...'
    })

# Settings / updates
(Get-Ui 'BtnSaveSettings').Add_Click({ Save-SettingsUi })
(Get-Ui 'BtnPasteGithubExample').Add_Click({
        (Get-Ui 'TxtUpdateUrl').Text = 'https://api.github.com/repos/YOUR_ORG/Lda/releases/latest'
        (Get-Ui 'TxtUpdateInfo').Text = 'Замените YOUR_ORG на ваш GitHub-организацию/пользователя и имя репозитория. Для автоустановки в релизе нужен ZIP + sha256 в JSON или отдельный манифест.'
    })
(Get-Ui 'BtnClearUpdateUrl').Add_Click({
        (Get-Ui 'TxtUpdateUrl').Text = ''
        (Get-Ui 'TxtUpdateInfo').Text = 'URL очищен. Обновления отключены — это нормально для локальной установки.'
    })
(Get-Ui 'BtnCheckUpdate').Add_Click({
        # silently persist URL before check
        $s = Get-LdaSettings -Reload
        $s.updates.updateUrl = ((Get-Ui 'TxtUpdateUrl').Text).Trim()
        Save-LdaSettings -Settings $s
        $info = Get-LdaUpdateInfo
        if (-not ((Get-Ui 'TxtUpdateUrl').Text).Trim()) {
            (Get-Ui 'TxtUpdateInfo').Text = "Текущая версия: $($info.CurrentVersion). URL не задан — проверка обновлений недоступна. Оставьте пустым или укажите GitHub Releases API / JSON."
        }
        else {
            $lines = @(
                "Текущая версия: $($info.CurrentVersion)",
                "Удалённая версия: $(if ($info.RemoteVersion) { $info.RemoteVersion } else { 'н/д' })",
                "Обновление доступно: $(if ($info.UpdateAvailable) { 'да' } else { 'нет' })",
                "Автоустановка разрешена: $(if ($info.CanInstall) { 'да (есть URL + SHA256)' } else { 'нет' })",
                "$(if ($info.Notes) { $info.Notes })",
                "$(if ($info.Message) { $info.Message })"
            )
            (Get-Ui 'TxtUpdateInfo').Text = ($lines | Where-Object { $_ }) -join "`r`n"
        }
    })

(Get-Ui 'BtnRefreshReports').Add_Click({ Refresh-Reports })
(Get-Ui 'BtnOpenReport').Add_Click({
        $item = (Get-Ui 'ListReports').SelectedItem
        if ($item -match '\[(.+)\]$') { Start-Process $Matches[1] }
        else { Start-Process (Join-Path (Get-LdaRoot) 'Reports') }
    })

(Get-Ui 'BtnTheme').Add_Click({
        if ($script:IsDark) { Set-ThemeLight; $script:IsDark = $false }
        else { Set-ThemeDark; $script:IsDark = $true }
    })

# Init
$os = Get-LdaOSInfo
$adminText = if ($os.IsAdmin) { 'Права: Администратор' } else { 'Права: обычный пользователь (для Security нужен Admin)' }
(Get-Ui 'TxtAdminBadge').Text = $adminText
(Get-Ui 'TxtAdminBadge').Foreground = if ($os.IsAdmin) {
    [System.Windows.Media.BrushConverter]::new().ConvertFromString('#34D399')
}
else {
    [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FBBF24')
}
(Get-Ui 'TxtVersionBar').Text = "v$(Get-LdaVersion)  ·  $($os.ComputerName)  ·  Domain=$(if ($os.IsDomainJoined) { 'да' } else { 'нет' })  ·  PS $($os.PowerShell)"
(Get-Ui 'TxtStatusBar').Text = 'Загрузка каталога...'

Load-CatalogData
Load-SettingsUi
Show-Page 'PageDashboard'
(Get-Ui 'TxtStatusBar').Text = "Готово · событий в каталоге: $($script:Catalog.Count)"
(Get-Ui 'GridResults').ItemsSource = $script:Results

if ($env:BURMALDA_GUI_AUTODEMO -eq '1') {
    $script:GuiAutoDemoStarted = $false
    $window.Add_ContentRendered({
            if ($script:GuiAutoDemoStarted) { return }
            $script:GuiAutoDemoStarted = $true
            try {
                Select-SafeDemoEvents
                $demo = @($script:Catalog | Where-Object { $_.Selected })
                (Get-Ui 'TxtStatusBar').Text = "GUI AutoDemo: запуск $(@($demo).Count) событий..."
                Start-LdaGuiBatch -Events $demo
            }
            catch {
                $out = $env:BURMALDA_GUI_RESULT
                if (-not $out) { $out = Join-Path $env:TEMP 'lda_gui_autodemo.json' }
                $payload = [ordered]@{ Ok = $false; Error = $_.Exception.Message; FinishedAt = (Get-Date).ToString('o') }
                [System.IO.File]::WriteAllText($out, ($payload | ConvertTo-Json -Depth 5), [System.Text.UTF8Encoding]::new($false))
                $window.Close()
            }
        })
}

[void]$window.ShowDialog()
