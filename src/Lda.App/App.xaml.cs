using System.Diagnostics;
using System.Windows;
using Lda.Core;
using Lda.Generators.Helpers;

namespace Lda.App;

public partial class App : Application
{
    protected override void OnStartup(StartupEventArgs e)
    {
        if (e.Args.Any(a => a.Equals("--credcheck", StringComparison.OrdinalIgnoreCase)))
        {
            Environment.Exit(NativeHelpers.RunCredCheck());
            return;
        }

        base.OnStartup(e);
        DispatcherUnhandledException += (_, args) =>
        {
            LdaLog.Error(args.Exception.ToString(), "App");
            args.Handled = true;
        };
        TaskScheduler.UnobservedTaskException += (_, args) =>
        {
            LdaLog.Error(args.Exception.ToString(), "App");
            args.SetObserved();
        };
        if (!LdaPaths.IsAdmin())
        {
            try
            {
                var exe = Environment.ProcessPath;
                if (!string.IsNullOrEmpty(exe))
                {
                    Process.Start(new ProcessStartInfo(exe)
                    {
                        UseShellExecute = true,
                        Verb = "runas"
                    });
                }
            }
            catch (System.ComponentModel.Win32Exception)
            {
                MessageBox.Show("LDA нужны права администратора. Запрос отклонён.", "LDA");
            }

            Shutdown();
            return;
        }

        var main = new MainWindow();
        MainWindow = main;
        ShutdownMode = ShutdownMode.OnMainWindowClose;
        main.Show();
    }
}
