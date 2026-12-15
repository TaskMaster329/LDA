using System.ServiceProcess;

namespace Lda.Svc;

internal static class Program
{
    private static void Main(string[] args)
    {
        var name = args.Length > 0 && !string.IsNullOrWhiteSpace(args[0]) ? args[0] : "LDA";
        ServiceBase.Run(new LabService(name));
    }
}

internal sealed class LabService : ServiceBase
{
    public LabService(string name)
    {
        ServiceName = name;
        CanStop = true;
        CanShutdown = true;
        AutoLog = true;
    }

    protected override void OnStart(string[] args)
    {
        // Stay in Running until SCM sends Stop — that transition is event 7036.
    }

    protected override void OnStop()
    {
    }
}
