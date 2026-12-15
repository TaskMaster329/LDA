using System.Diagnostics;
using System.Windows;
using Lda.Core;

namespace Lda.App;

public partial class App : Application
{
    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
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
