using System.Diagnostics;
using System.Diagnostics.Eventing.Reader;
using Lda.Core.Models;
using Lda.Generators.Helpers;

namespace Lda.Generators.Handlers;

public static class ServiceGenerators
{
    public static IEnumerable<IEventGenerator> All { get; } = new IEventGenerator[]
    {
        new SvcInstall7045(),
        new SvcInstall4697(),
        new SvcState7036(),
        new SvcFail7000(),
        new SvcTimeout7009(),
        new SvcHang7011(),
        new SvcErr7023(),
        new SvcRecover7031(),
        new SvcCrash7034(),
        new SvcDepend7001()
    };

    private sealed class SvcInstall7045 : SimpleGenerator
    {
        public override string CatalogKey => "Service Control Manager:7045";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var name = NativeHelpers.CreateService(context);
            return Task.FromResult(Ok($"Service installed {name}", name));
        }
    }

    private sealed class SvcInstall4697 : SimpleGenerator
    {
        public override string CatalogKey => "Microsoft-Windows-Security-Auditing:4697";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var name = NativeHelpers.CreateService(context);
            return Task.FromResult(Ok($"Service installed (Security) {name}", name));
        }
    }

    private sealed class SvcState7036 : SimpleGenerator
    {
        public override string CatalogKey => "Service Control Manager:7036";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var name = NativeHelpers.CreateService(context, binPath: NativeHelpers.FindSvcExe());
            NativeHelpers.StartStopService(name, requireRunning: true);
            return Task.FromResult(Ok($"Service state change {name}", name));
        }
    }

    private sealed class SvcFail7000 : SimpleGenerator
    {
        public override string CatalogKey => "Service Control Manager:7000";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var name = NativeHelpers.MakeName(context.Settings, "Bad" + Random.Shared.Next(1000, 9999)).Replace("_", "");
            if (name.Length > 20) name = name[..20];
            NativeHelpers.Run("sc.exe", $"create \"{name}\" binPath= \"C:\\Windows\\System32\\missing_lda.exe\" start= demand");
            context.RegisterRollback(new RollbackAction { Type = "Service", Target = name, Marker = context.Marker });
            NativeHelpers.Run("sc.exe", $"start \"{name}\"");
            return Task.FromResult(Ok($"Service start fail {name}", name));
        }
    }

    private sealed class SvcTimeout7009 : SimpleGenerator
    {
        public override string CatalogKey => "Service Control Manager:7009";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var ping = Path.Combine(Environment.SystemDirectory, "ping.exe");
            var image = $"\\\"{ping}\\\" -n 40 127.0.0.1";
            using (NativeHelpers.ShortenPipeTimeout(4000))
            {
                var since = DateTime.UtcNow.AddSeconds(-2);
                var name = NativeHelpers.CreateService(context, binPath: image);
                try
                {
                    NativeHelpers.Run("sc.exe", $"start \"{name}\"");
                }
                catch (System.TimeoutException)
                {
                    // SCM is still waiting; the event is the point of the wait.
                }
                WaitForSystemEvent(7009, since, TimeSpan.FromSeconds(40), ct);
                try { NativeHelpers.KillServiceProcess(name); } catch { /* ping already exited */ }
                return Task.FromResult(Ok($"Service pipe timeout {name}", name));
            }
        }
    }

    private sealed class SvcHang7011 : SimpleGenerator
    {
        public override string CatalogKey => "Service Control Manager:7011";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var name = NativeHelpers.CreateService(context, binPath: NativeHelpers.FindSvcExe(), extraArgs: "hang");
            using (var sc = new System.ServiceProcess.ServiceController(name))
            {
                sc.Start();
                sc.WaitForStatus(System.ServiceProcess.ServiceControllerStatus.Running, TimeSpan.FromSeconds(20));
            }

            var since = DateTime.UtcNow.AddSeconds(-1);
            using var stop = Process.Start(new ProcessStartInfo
            {
                FileName = Path.Combine(Environment.SystemDirectory, "sc.exe"),
                Arguments = $"stop \"{name}\"",
                UseShellExecute = false,
                CreateNoWindow = true
            });
            try
            {
                WaitForSystemEvent(7011, since, TimeSpan.FromSeconds(40), ct);
            }
            finally
            {
                try { NativeHelpers.KillServiceProcess(name); } catch { /* already stopped */ }
                try { stop?.WaitForExit(15_000); } catch { /* stop command */ }
            }
            return Task.FromResult(Ok($"Service stop timeout {name}", name));
        }
    }

    private sealed class SvcErr7023 : SimpleGenerator
    {
        public override string CatalogKey => "Service Control Manager:7023";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var name = NativeHelpers.CreateService(context, binPath: NativeHelpers.FindSvcExe(), extraArgs: "error");
            NativeHelpers.Run("sc.exe", $"start \"{name}\"");
            return Task.FromResult(Ok($"Service terminated with an error {name}", name));
        }
    }

    private sealed class SvcRecover7031 : SimpleGenerator
    {
        public override string CatalogKey => "Service Control Manager:7031";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var name = NativeHelpers.CreateService(context, binPath: NativeHelpers.FindSvcExe());
            NativeHelpers.Run("sc.exe", $"failure \"{name}\" reset= 86400 actions= restart/120000");
            try
            {
                using (var sc = new System.ServiceProcess.ServiceController(name))
                {
                    sc.Start();
                    sc.WaitForStatus(System.ServiceProcess.ServiceControllerStatus.Running, TimeSpan.FromSeconds(20));
                }
                NativeHelpers.KillServiceProcess(name);
                Thread.Sleep(1500);
            }
            finally
            {
                NativeHelpers.Run("sc.exe", $"failure \"{name}\" reset= 0 actions= \"\"");
            }
            return Task.FromResult(Ok($"Service crash with recovery {name}", name));
        }
    }

    private sealed class SvcCrash7034 : SimpleGenerator
    {
        public override string CatalogKey => "Service Control Manager:7034";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var name = NativeHelpers.CreateService(context, binPath: NativeHelpers.FindSvcExe());
            using (var sc = new System.ServiceProcess.ServiceController(name))
            {
                sc.Start();
                sc.WaitForStatus(System.ServiceProcess.ServiceControllerStatus.Running, TimeSpan.FromSeconds(20));
            }
            NativeHelpers.KillServiceProcess(name);
            Thread.Sleep(1500);
            return Task.FromResult(Ok($"Service process killed {name}", name));
        }
    }

    private sealed class SvcDepend7001 : SimpleGenerator
    {
        public override string CatalogKey => "Service Control Manager:7001";
        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            var parent = NativeHelpers.MakeName(context.Settings, "Dep" + Random.Shared.Next(1000, 9999)).Replace("_", "");
            if (parent.Length > 20) parent = parent[..20];
            NativeHelpers.Run("sc.exe", $"create \"{parent}\" binPath= \"C:\\Windows\\System32\\missing_lda.exe\" start= demand");
            context.RegisterRollback(new RollbackAction { Type = "Service", Target = parent, Marker = context.Marker });
            var child = NativeHelpers.CreateService(context, binPath: NativeHelpers.FindSvcExe());
            NativeHelpers.Run("sc.exe", $"config \"{child}\" depend= {parent}");
            NativeHelpers.Run("sc.exe", $"start \"{child}\"");
            return Task.FromResult(Ok($"Dependent service {child} on failed {parent}", child));
        }
    }

    private static void WaitForSystemEvent(int eventId, DateTime sinceUtc, TimeSpan budget, CancellationToken ct)
    {
        var deadline = DateTime.UtcNow + budget;
        while (DateTime.UtcNow < deadline)
        {
            ct.ThrowIfCancellationRequested();
            if (SystemEventExists(eventId, sinceUtc)) return;
            Thread.Sleep(400);
        }
    }

    private static bool SystemEventExists(int eventId, DateTime sinceUtc)
    {
        try
        {
            var query = new EventLogQuery("System", PathType.LogName, $"*[System[(EventID={eventId})]]")
            {
                ReverseDirection = true
            };
            using var reader = new EventLogReader(query);
            using var rec = reader.ReadEvent();
            return rec?.TimeCreated != null && rec.TimeCreated.Value.ToUniversalTime() >= sinceUtc;
        }
        catch
        {
            return false;
        }
    }
}
