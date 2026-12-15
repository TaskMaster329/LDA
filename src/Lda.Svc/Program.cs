using System.ServiceProcess;

namespace Lda.Svc;

internal static class Program
{
    private static void Main(string[] args)
    {
        var positional = args.Where(a => !string.IsNullOrWhiteSpace(a) && !a.StartsWith('-')).ToArray();
        var name = positional.Length > 0 ? positional[0] : "LDA";
        var mode = positional.Length > 1 ? positional[1] : "";
        ServiceBase.Run(new LabService(name, mode));
    }
}

internal sealed class LabService : ServiceBase
{
    private readonly string _mode;

    public LabService(string name, string mode)
    {
        _mode = mode;
        ServiceName = name;
        CanStop = true;
        CanShutdown = true;
        AutoLog = true;
    }

    protected override void OnStart(string[] args)
    {
        if (_mode.Equals("error", StringComparison.OrdinalIgnoreCase))
        {
            // SCM records 7023 from the Win32 exit code. Do not call StartServiceCtrlDispatcher success path.
            ExitCode = 1066;
            throw new InvalidOperationException("LDA lab service start error");
        }
    }

    protected override void OnStop()
    {
        if (_mode.Equals("hang", StringComparison.OrdinalIgnoreCase))
        {
            // Short wait hint, then do not answer. SCM writes 7011.
            RequestAdditionalTime(2500);
            Thread.Sleep(TimeSpan.FromSeconds(45));
        }
    }
}
