using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Runtime.CompilerServices;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using Lda.Core;
using Lda.Core.Catalog;
using Lda.Core.Models;
using Lda.Core.Orchestration;
using Lda.Generators;
using Lda.Packager;
using Microsoft.Win32;

namespace Lda.App;

public partial class MainWindow : Window
{
    private readonly CatalogService _catalog = new();
    private readonly ObservableCollection<CatalogRow> _all = new();
    private readonly ObservableCollection<CatalogRow> _visible = new();
    private readonly ObservableCollection<ResultRow> _results = new();
    private CatalogRow? _details;
    private CancellationTokenSource? _cts;
    private string? _lastReportDir;

    public MainWindow()
    {
        InitializeComponent();
        Title = "LDA";
        TxtAdminBadge.Text = LdaPaths.IsAdmin() ? "Права: Administrator" : "Права: нужен Admin";
        TxtVersion.Text = "v" + LdaPaths.GetVersion();
        GridCatalog.ItemsSource = _visible;
        GridResults.ItemsSource = _results;
        foreach (var line in LdaLog.Snapshot())
            AppendLog(line);
        LdaLog.LineWritten += OnLogLine;
        Closed += (_, _) => LdaLog.LineWritten -= OnLogLine;
        LdaLog.Info($"Журнал: {LdaLog.CurrentFile}", "App");
        LoadCatalog();
        LoadSettingsUi();
        RefreshReports();
        ShowPage("Home");
    }

    private void LoadCatalog()
    {
        _all.Clear();
        foreach (var e in _catalog.GetEvents(reload: true))
        {
            var row = CatalogRow.From(e);
            row.PropertyChanged += (_, args) =>
            {
                if (args.PropertyName == nameof(CatalogRow.Selected))
                    Dispatcher.Invoke(UpdateSelected);
            };
            _all.Add(row);
        }

        CmbProvider.ItemsSource = BuildFilter(_all.Select(r => r.Provider));
        CmbChannel.ItemsSource = BuildFilter(_all.Select(r => r.ChannelShort));
        CmbCategory.ItemsSource = BuildFilter(_all.Select(r => r.Category));
        CmbStatus.ItemsSource = new[] { "(все)", "SUPPORTED", "CONDITIONAL", "MANUAL", "UNSUPPORTED" };
        CmbProvider.SelectedIndex = 0;
        CmbChannel.SelectedIndex = 0;
        CmbCategory.SelectedIndex = 0;
        CmbStatus.SelectedIndex = 0;

        ApplyFilter();
        UpdateStats();
        TxtStatus.Text = $"Каталог LDA: {_all.Count} событий";
    }

    private static List<string> BuildFilter(IEnumerable<string> values)
    {
        var list = new List<string> { "(все)" };
        list.AddRange(values.Where(v => !string.IsNullOrWhiteSpace(v)).Distinct().OrderBy(v => v));
        return list;
    }

    private void ApplyFilter()
    {
        IEnumerable<CatalogRow> q = _all;
        if (int.TryParse(TxtFilterId.Text?.Trim(), out var id))
            q = q.Where(r => r.EventId == id);
        var name = TxtFilterName.Text?.Trim();
        if (!string.IsNullOrEmpty(name))
            q = q.Where(r => r.NameRu.Contains(name, StringComparison.OrdinalIgnoreCase)
                             || r.CatalogKey.Contains(name, StringComparison.OrdinalIgnoreCase));
        if (CmbProvider.SelectedItem is string p && p != "(все)")
            q = q.Where(r => r.Provider == p);
        if (CmbChannel.SelectedItem is string ch && ch != "(все)")
            q = q.Where(r => r.ChannelShort == ch);
        if (CmbCategory.SelectedItem is string cat && cat != "(все)")
            q = q.Where(r => r.Category == cat);
        if (CmbStatus.SelectedItem is string st && st != "(все)")
            q = q.Where(r => r.SupportStatus == st);

        _visible.Clear();
        foreach (var r in q) _visible.Add(r);
        UpdateSelected();
    }

    private void UpdateSelected()
    {
        var n = _all.Count(r => r.Selected);
        TxtSelected.Text = $"Выбрано: {n}";
        HeroSelected.Text = n.ToString();
    }

    private void UpdateStats()
    {
        StatTotal.Text = _all.Count.ToString();
        StatSupported.Text = _all.Count(r => r.SupportStatus == "SUPPORTED").ToString();
        StatConditional.Text = _all.Count(r => r.SupportStatus == "CONDITIONAL").ToString();
        StatManual.Text = _all.Count(r => r.SupportStatus == "MANUAL").ToString();
        StatUnsupported.Text = _all.Count(r => r.SupportStatus == "UNSUPPORTED").ToString();
        StatLastRun.Text = string.IsNullOrEmpty(_lastReportDir) ? "ещё не запускали" : Path.GetFileName(_lastReportDir);
    }

    private void ShowPage(string page)
    {
        PageHome.Visibility = page == "Home" ? Visibility.Visible : Visibility.Collapsed;
        PageCatalog.Visibility = page == "Catalog" ? Visibility.Visible : Visibility.Collapsed;
        PageDetails.Visibility = page == "Details" ? Visibility.Visible : Visibility.Collapsed;
        PageRun.Visibility = page == "Run" ? Visibility.Visible : Visibility.Collapsed;
        PageReports.Visibility = page == "Reports" ? Visibility.Visible : Visibility.Collapsed;
        PageSettings.Visibility = page == "Settings" ? Visibility.Visible : Visibility.Collapsed;

        SetNav(NavHome, page == "Home");
        SetNav(NavCatalog, page == "Catalog");
        SetNav(NavDetails, page == "Details");
        SetNav(NavRun, page == "Run");
        SetNav(NavReports, page == "Reports");
        SetNav(NavSettings, page == "Settings");
        (TxtPageTitle.Text, TxtPageHint.Text) = page switch
        {
            "Catalog" => ("Каталог", "Фильтр, выбор и экспорт событий"),
            "Details" => ("Карточка", "Требования, ограничения и план генерации"),
            "Run" => ("Запуск", "Сначала обычные события, затем групповая политика, reboot и shutdown — в конце"),
            "Reports" => ("Отчёты", "JSON, CSV и текст последнего прогона"),
            "Settings" => ("Настройки", "Таймауты проверки журнала и тестовые объекты"),
            _ => ("Обзор", "Сводка каталога и быстрые действия")
        };
    }

    private bool _navCollapsed;

    private void BtnCollapse_Click(object sender, RoutedEventArgs e)
    {
        _navCollapsed = !_navCollapsed;
        SidebarColumn.Width = new GridLength(_navCollapsed ? 76 : 248);
        var labels = _navCollapsed ? Visibility.Collapsed : Visibility.Visible;
        BrandText.Visibility = labels;
        BrandSub.Visibility = labels;
        TxtUserCaption.Visibility = labels;
        NavHomeLabel.Visibility = labels;
        NavCatalogLabel.Visibility = labels;
        NavDetailsLabel.Visibility = labels;
        NavRunLabel.Visibility = labels;
        NavReportsLabel.Visibility = labels;
        NavSettingsLabel.Visibility = labels;
    }

    private static void SetNav(Button btn, bool active)
    {
        btn.Style = (Style)Application.Current.FindResource(active ? "NavBtnActive" : "NavBtn");
    }

    private void Nav_Click(object sender, RoutedEventArgs e)
    {
        if (sender is Button b && b.Tag is string tag)
            ShowPage(tag);
    }

    private void BtnGoCatalog_Click(object sender, RoutedEventArgs e) => ShowPage("Catalog");
    private void BtnGoRun_Click(object sender, RoutedEventArgs e) => ShowPage("Run");
    private void BtnGoReports_Click(object sender, RoutedEventArgs e) { RefreshReports(); ShowPage("Reports"); }

    private void BtnSafeDemo_Click(object sender, RoutedEventArgs e)
    {
        foreach (var r in _all)
            r.Selected = r.EventId is 4688 or 4720 && r.SupportStatus == "SUPPORTED";
        ApplyFilter();
        ShowPage("Catalog");
        TxtStatus.Text = "Выбраны безопасные демо-события 4688 / 4720";
    }

    private void Stat_Click(object sender, RoutedEventArgs e)
    {
        if (sender is not Button b || b.Tag is not string tag) return;
        CmbStatus.SelectedItem = tag == "all" ? "(все)" : tag;
        TxtFilterId.Text = "";
        TxtFilterName.Text = "";
        ApplyFilter();
        ShowPage("Catalog");
    }

    private void BtnFilter_Click(object sender, RoutedEventArgs e) => ApplyFilter();
    private void BtnRefresh_Click(object sender, RoutedEventArgs e) => LoadCatalog();

    private void BtnSelectAll_Click(object sender, RoutedEventArgs e)
    {
        foreach (var r in _visible) r.Selected = true;
        UpdateSelected();
    }

    private void BtnClear_Click(object sender, RoutedEventArgs e)
    {
        foreach (var r in _all) r.Selected = false;
        UpdateSelected();
    }

    private void BtnSelectSupported_Click(object sender, RoutedEventArgs e)
    {
        foreach (var r in _all)
            r.Selected = r.SupportStatus == "SUPPORTED";
        ApplyFilter();
    }

    private void GridCatalog_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (GridCatalog.SelectedItem is CatalogRow row)
            ShowDetails(row);
    }

    private void GridCatalog_MouseDoubleClick(object sender, MouseButtonEventArgs e)
    {
        if (GridCatalog.SelectedItem is CatalogRow row)
        {
            ShowDetails(row);
            ShowPage("Details");
        }
    }

    private void ShowDetails(CatalogRow row)
    {
        _details = row;
        var e = row.Source;
        DetTitle.Text = $"{e.EventId} — {row.NameRu}";
        DetBody.Text = string.Join("\n",
            $"Ключ: {e.CatalogKey}",
            $"Provider: {e.Provider}",
            $"Channel: {e.Channel}",
            $"Категория: {e.Category}",
            $"Статус: {e.SupportStatusRu} ({e.SupportStatus})",
            $"Откат: {e.Rollback}",
            $"Метод: {e.GenerationMethod}",
            $"Audit: {string.Join(", ", e.AuditPolicy)}",
            "",
            "Ограничения:",
            string.IsNullOrWhiteSpace(e.Limitations) ? "—" : e.Limitations,
            "",
            "План действий:",
            string.IsNullOrWhiteSpace(e.PlannedActions) ? "—" : e.PlannedActions,
            "",
            e.RequiresConfirmation ? "⚠ Требуется явное подтверждение" : "");
    }

    private void BtnDetailsSelect_Click(object sender, RoutedEventArgs e)
    {
        if (_details == null) return;
        _details.Selected = true;
        UpdateSelected();
        ShowPage("Catalog");
    }

    private async void BtnRun_Click(object sender, RoutedEventArgs e)
        => await RunEventsAsync(_all.Where(r => r.Selected).Select(r => r.ToEvent()).ToList());

    private async void BtnRunFiltered_Click(object sender, RoutedEventArgs e)
        => await RunEventsAsync(_visible.Select(r => r.ToEvent()).ToList());

    private async Task RunEventsAsync(List<CatalogEvent> events)
    {
        if (events.Count == 0)
        {
            MessageBox.Show(this, "Выберите события в каталоге.", "LDA", MessageBoxButton.OK, MessageBoxImage.Information);
            return;
        }

        if (ChkConfirm.IsChecked == true && events.Any(PowerCycleEvents.IsDeferred))
        {
            var reboot = events.Any(PowerCycleEvents.PrefersReboot);
            var kind = reboot ? "перезагрузка" : "выключение";
            var answer = MessageBox.Show(
                this,
                $"Сначала выполнятся остальные события.\nВ конце очереди — {kind} через 20 секунд.\nОтмена после старта: shutdown /a",
                "LDA",
                MessageBoxButton.OKCancel,
                MessageBoxImage.Warning);
            if (answer != MessageBoxResult.OK) return;
        }

        _cts?.Cancel();
        _cts = new CancellationTokenSource();
        BtnRun.IsEnabled = false;
        BtnCancel.IsEnabled = true;
        Progress.Value = 0;
        _results.Clear();
        ShowPage("Run");
        TxtRunLive.Text = "Выполняется…";
        TxtStatus.Text = $"Запуск {events.Count} событий…";

        try
        {
            var settings = _catalog.GetSettings();
            settings.Execution.ParallelEnabled = ChkParallel.IsChecked == true;
            var orch = new BatchOrchestrator(_catalog, GeneratorRegistry.CreateAll());
            var done = 0;
            var progress = new Progress<ExecutionResult>(r =>
            {
                Dispatcher.Invoke(() =>
                {
                    done++;
                    Progress.Value = 100.0 * done / events.Count;
                    TxtRunLive.Text = $"{r.CatalogKey}: {StatusRu(r.GenerationStatus)}";
                    _results.Insert(0, ResultRow.From(r));
                });
            });

            var batch = await orch.RunAsync(
                events,
                ChkConfirm.IsChecked == true,
                ChkDomain.IsChecked == true,
                progress,
                _cts.Token);

            _lastReportDir = batch.ReportDirectory;
            UpdateStats();
            TxtRunLive.Text = $"Готово · OK {batch.Generated} · Fail {batch.Failed} · Skip {batch.Skipped}";
            TxtStatus.Text = $"Отчёт: {batch.ReportDirectory}";
            MessageBox.Show(
                $"Generated={batch.Generated}\nFailed={batch.Failed}\nSkipped={batch.Skipped}\nRollbackFailed={batch.RollbackFailed}\n\n{batch.ReportDirectory}",
                "LDA — результат");
        }
        catch (OperationCanceledException)
        {
            TxtRunLive.Text = "Отменено";
            TxtStatus.Text = "Запуск отменён пользователем";
        }
        catch (Exception ex)
        {
            MessageBox.Show(ex.Message, "LDA", MessageBoxButton.OK, MessageBoxImage.Error);
            TxtStatus.Text = "Ошибка: " + ex.Message;
        }
        finally
        {
            BtnRun.IsEnabled = true;
            UpdateSelected();
        }
    }

    private readonly Queue<string> _logLines = new();

    private void OnLogLine(string line)
    {
        if (!Dispatcher.CheckAccess())
        {
            Dispatcher.BeginInvoke(() => OnLogLine(line));
            return;
        }
        AppendLog(line);
    }

    private void AppendLog(string line)
    {
        _logLines.Enqueue(line);
        while (_logLines.Count > 400)
            _logLines.Dequeue();
        TxtLog.Text = string.Join(Environment.NewLine, _logLines);
        TxtLog.ScrollToEnd();
    }

    private void BtnOpenLog_Click(object sender, RoutedEventArgs e)
    {
        Directory.CreateDirectory(LdaPaths.LogsDir);
        Process.Start(new ProcessStartInfo(LdaPaths.LogsDir) { UseShellExecute = true });
    }

    private void BtnCancel_Click(object sender, RoutedEventArgs e)
    {
        _cts?.Cancel();
        TxtStatus.Text = "Отмена запрошена — текущие задачи завершат откат…";
    }

    private void BtnExport_Click(object sender, RoutedEventArgs e)
    {
        var selected = _all.Where(r => r.Selected).Select(r => r.ToEvent()).ToList();
        if (selected.Count == 0)
        {
            MessageBox.Show("Выберите события в каталоге.", "LDA");
            return;
        }

        var dlg = new SaveFileDialog
        {
            Title = "Экспорт задачи LDA",
            Filter = "PowerShell (*.ps1)|*.ps1",
            FileName = $"LDA-Task-{DateTime.Now:yyyyMMdd-HHmmss}.ps1"
        };
        if (dlg.ShowDialog() != true) return;

        try
        {
            var payload = AppContext.BaseDirectory;
            var cliPublish = Path.Combine(LdaPaths.Root, "publish", "cli");
            if (Directory.Exists(cliPublish) && File.Exists(Path.Combine(cliPublish, "lda.exe")))
                payload = cliPublish;

            var packager = new TaskPackager();
            var result = packager.Export(selected, dlg.FileName, payload, includeParallel: ChkParallel.IsChecked == true);
            TxtStatus.Text = $"Экспорт: {result.OutputPath}";
            MessageBox.Show(
                $"Файл: {result.OutputPath}\nСобытий: {result.EventCount}\nОткат: включён\n\nКлиенту достаточно этого .ps1.",
                "LDA — экспорт задачи");
        }
        catch (Exception ex)
        {
            MessageBox.Show(ex.Message, "LDA", MessageBoxButton.OK, MessageBoxImage.Error);
        }
    }

    private void RefreshReports()
    {
        ListReports.Items.Clear();
        var dir = LdaPaths.ReportsDir;
        if (!Directory.Exists(dir)) return;
        foreach (var d in Directory.GetDirectories(dir).OrderByDescending(x => x))
            ListReports.Items.Add(d);
    }

    private void BtnRefreshReports_Click(object sender, RoutedEventArgs e) => RefreshReports();

    private void BtnOpenReport_Click(object sender, RoutedEventArgs e)
    {
        var path = ListReports.SelectedItem as string ?? _lastReportDir;
        if (string.IsNullOrEmpty(path) || !Directory.Exists(path))
        {
            MessageBox.Show("Выберите отчёт в списке.", "LDA");
            return;
        }
        Process.Start(new ProcessStartInfo { FileName = path, UseShellExecute = true });
    }

    private void LoadSettingsUi()
    {
        var s = _catalog.GetSettings(reload: true);
        TxtTimeout.Text = s.Verifier.TimeoutSeconds.ToString();
        TxtPoll.Text = s.Verifier.PollIntervalMs.ToString();
        TxtDelay.Text = s.Execution.DelayBetweenEventsMs.ToString();
        TxtMaxParallel.Text = s.Execution.MaxParallel.ToString();
        TxtPrefix.Text = s.TestObjects.NamePrefix;
        TxtSettingsInfo.Text = $"Файл: {Path.Combine(LdaPaths.CatalogDir, "settings.json")}";
    }

    private void BtnSaveSettings_Click(object sender, RoutedEventArgs e)
    {
        try
        {
            var s = _catalog.GetSettings();
            if (int.TryParse(TxtTimeout.Text, out var t)) s.Verifier.TimeoutSeconds = t;
            if (int.TryParse(TxtPoll.Text, out var p)) s.Verifier.PollIntervalMs = p;
            if (int.TryParse(TxtDelay.Text, out var d)) s.Execution.DelayBetweenEventsMs = d;
            if (int.TryParse(TxtMaxParallel.Text, out var m)) s.Execution.MaxParallel = Math.Clamp(m, 1, 8);
            s.TestObjects.NamePrefix = string.IsNullOrWhiteSpace(TxtPrefix.Text) ? "LDA_" : TxtPrefix.Text.Trim();
            s.DisplayName = "LDA";
            s.Version = LdaPaths.GetVersion();

            var path = Path.Combine(LdaPaths.CatalogDir, "settings.json");
            File.WriteAllText(path, JsonSerializer.Serialize(s, new JsonSerializerOptions { WriteIndented = true }));
            _catalog.GetSettings(reload: true);
            TxtSettingsInfo.Text = "Сохранено: " + path;
            TxtStatus.Text = "Настройки сохранены";
        }
        catch (Exception ex)
        {
            MessageBox.Show(ex.Message, "LDA", MessageBoxButton.OK, MessageBoxImage.Error);
        }
    }

    private static string StatusRu(GenerationStatus s) => s switch
    {
        GenerationStatus.Generated => "Успех",
        GenerationStatus.Failed => "Ошибка",
        GenerationStatus.Timeout => "Таймаут",
        GenerationStatus.Skipped => "Пропущено",
        GenerationStatus.ManualRequired => "Вручную",
        GenerationStatus.Verifying => "Проверка",
        GenerationStatus.Generating => "Генерация",
        _ => s.ToString()
    };
}

public sealed class CatalogRow : INotifyPropertyChanged
{
    private bool _selected;
    public bool Selected { get => _selected; set { _selected = value; OnPropertyChanged(); } }
    public string CatalogKey { get; set; } = "";
    public int EventId { get; set; }
    public string NameRu { get; set; } = "";
    public string Provider { get; set; } = "";
    public string ChannelShort { get; set; } = "";
    public string Category { get; set; } = "";
    public string SupportStatus { get; set; } = "";
    public string SupportStatusRu { get; set; } = "";
    public string Rollback { get; set; } = "";
    public CatalogEvent Source { get; set; } = new();

    public static CatalogRow From(CatalogEvent e) => new()
    {
        CatalogKey = e.CatalogKey,
        EventId = e.EventId,
        NameRu = string.IsNullOrWhiteSpace(e.NameRu) ? e.Name : e.NameRu,
        Provider = e.Provider,
        ChannelShort = e.ChannelShort,
        Category = e.Category,
        SupportStatus = e.SupportStatus,
        SupportStatusRu = e.SupportStatusRu,
        Rollback = e.Rollback,
        Source = e
    };

    public CatalogEvent ToEvent() => Source;

    public event PropertyChangedEventHandler? PropertyChanged;
    private void OnPropertyChanged([CallerMemberName] string? n = null) =>
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(n));
}

public sealed class ResultRow
{
    public string CatalogKey { get; set; } = "";
    public int EventId { get; set; }
    public string StatusRu { get; set; } = "";
    public string RollbackStatus { get; set; } = "";
    public string EventRecordId { get; set; } = "";
    public string Message { get; set; } = "";

    public static ResultRow From(ExecutionResult r) => new()
    {
        CatalogKey = r.CatalogKey,
        EventId = r.EventId,
        StatusRu = r.GenerationStatus switch
        {
            GenerationStatus.Generated => "Успех",
            GenerationStatus.Failed => "Ошибка",
            GenerationStatus.Timeout => "Таймаут",
            GenerationStatus.Skipped => "Пропущено",
            GenerationStatus.ManualRequired => "Вручную",
            _ => r.GenerationStatus.ToString()
        },
        RollbackStatus = r.RollbackStatus,
        EventRecordId = r.EventRecordId?.ToString() ?? "",
        Message = r.Message ?? r.Error ?? ""
    };
}
