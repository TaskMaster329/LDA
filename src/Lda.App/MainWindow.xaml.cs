using System.Collections.ObjectModel;
using System.ComponentModel;
using System.IO;
using System.Runtime.CompilerServices;
using System.Windows;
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
    private readonly ObservableCollection<CatalogRow> _rows = new();

    public MainWindow()
    {
        InitializeComponent();
        TxtAdmin.Text = LdaPaths.IsAdmin() ? "Права: Administrator" : "Права: обычный пользователь (нужен Admin)";
        LoadCatalog();
    }

    private void LoadCatalog()
    {
        _rows.Clear();
        foreach (var e in _catalog.GetEvents())
            _rows.Add(CatalogRow.From(e));
        GridCatalog.ItemsSource = _rows;
        UpdateSelected();
        TxtStatus.Text = $"Каталог LDA: {_rows.Count} событий (v{LdaPaths.GetVersion()})";
    }

    private void UpdateSelected()
    {
        TxtSelected.Text = $"Выбрано: {_rows.Count(r => r.Selected)}";
    }

    private void BtnSelectSupported_Click(object sender, RoutedEventArgs e)
    {
        foreach (var r in _rows)
            r.Selected = r.SupportStatus == "SUPPORTED";
        GridCatalog.Items.Refresh();
        UpdateSelected();
    }

    private void BtnClear_Click(object sender, RoutedEventArgs e)
    {
        foreach (var r in _rows) r.Selected = false;
        GridCatalog.Items.Refresh();
        UpdateSelected();
    }

    private async void BtnRun_Click(object sender, RoutedEventArgs e)
    {
        var selected = _rows.Where(r => r.Selected).Select(r => r.ToEvent()).ToList();
        if (selected.Count == 0)
        {
            MessageBox.Show("Выберите события.", "LDA");
            return;
        }

        BtnRun.IsEnabled = false;
        Progress.Value = 0;
        TxtStatus.Text = "Запуск...";
        try
        {
            var settings = _catalog.GetSettings();
            settings.Execution.ParallelEnabled = ChkParallel.IsChecked == true;
            var orch = new BatchOrchestrator(_catalog, GeneratorRegistry.CreateAll());
            var done = 0;
            var progress = new Progress<ExecutionResult>(r =>
            {
                done++;
                Progress.Value = 100.0 * done / selected.Count;
                TxtStatus.Text = $"{r.CatalogKey}: {r.GenerationStatus}";
            });
            var batch = await orch.RunAsync(selected, ChkConfirm.IsChecked == true, ChkDomain.IsChecked == true, progress);
            TxtStatus.Text = $"Готово: Generated={batch.Generated} Failed={batch.Failed} Skipped={batch.Skipped} → {batch.ReportDirectory}";
            MessageBox.Show(
                $"Generated={batch.Generated}\nFailed={batch.Failed}\nSkipped={batch.Skipped}\nReport:\n{batch.ReportDirectory}",
                "LDA");
        }
        catch (Exception ex)
        {
            MessageBox.Show(ex.Message, "LDA", MessageBoxButton.OK, MessageBoxImage.Error);
        }
        finally
        {
            BtnRun.IsEnabled = true;
            UpdateSelected();
        }
    }

    private void BtnExport_Click(object sender, RoutedEventArgs e)
    {
        var selected = _rows.Where(r => r.Selected).Select(r => r.ToEvent()).ToList();
        if (selected.Count == 0)
        {
            MessageBox.Show("Выберите события.", "LDA");
            return;
        }

        var dlg = new SaveFileDialog
        {
            Filter = "PowerShell (*.ps1)|*.ps1",
            FileName = $"LDA-Task-{DateTime.Now:yyyyMMdd-HHmmss}.ps1"
        };
        if (dlg.ShowDialog() != true) return;

        try
        {
            var payload = AppContext.BaseDirectory;
            // Prefer published CLI payload if present beside app
            var cliPublish = Path.Combine(LdaPaths.Root, "publish", "cli");
            if (Directory.Exists(cliPublish)) payload = cliPublish;

            var packager = new TaskPackager();
            var result = packager.Export(selected, dlg.FileName, payload, includeParallel: ChkParallel.IsChecked == true);
            TxtStatus.Text = $"Экспорт: {result.OutputPath}";
            MessageBox.Show($"Файл: {result.OutputPath}\nСобытий: {result.EventCount}\nОткат: включён", "LDA — экспорт задачи");
        }
        catch (Exception ex)
        {
            MessageBox.Show(ex.Message, "LDA", MessageBoxButton.OK, MessageBoxImage.Error);
        }
    }
}

public sealed class CatalogRow : INotifyPropertyChanged
{
    private bool _selected;
    public bool Selected { get => _selected; set { _selected = value; OnPropertyChanged(); } }
    public string CatalogKey { get; set; } = "";
    public int EventId { get; set; }
    public string NameRu { get; set; } = "";
    public string ChannelShort { get; set; } = "";
    public string SupportStatus { get; set; } = "";
    public string SupportStatusRu { get; set; } = "";
    public string Rollback { get; set; } = "";
    public CatalogEvent Source { get; set; } = new();

    public static CatalogRow From(CatalogEvent e) => new()
    {
        CatalogKey = e.CatalogKey,
        EventId = e.EventId,
        NameRu = string.IsNullOrWhiteSpace(e.NameRu) ? e.Name : e.NameRu,
        ChannelShort = e.ChannelShort,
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
