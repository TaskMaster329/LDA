using System.Diagnostics;
using System.IO.Pipes;
using Lda.Core.Models;
using Lda.Generators.Helpers;

namespace Lda.Generators.Handlers;

public static class SysmonGenerators
{
    public static IEnumerable<IEventGenerator> All { get; } =
        new[] { 1, 3, 5, 7, 11, 12, 13, 15, 17, 18, 22, 23 }
            .Select(id => (IEventGenerator)new SysmonById(id))
            .ToArray();

    private sealed class SysmonById : SimpleGenerator
    {
        private readonly int _id;
        public SysmonById(int id) => _id = id;
        public override string CatalogKey => $"Microsoft-Windows-Sysmon:{_id}";

        public override Task<GeneratorResult> GenerateAsync(GenerationContext context, CancellationToken ct = default)
        {
            if (!NativeHelpers.SysmonPresent())
                return Task.FromResult(Skip("Sysmon не установлен", "NOT_AVAILABLE"));

            if (_id is 17 or 18)
            {
                var pipe = "LDA" + context.Marker.Replace("-", "");
                using var server = new NamedPipeServerStream(pipe, PipeDirection.InOut, 1, PipeTransmissionMode.Byte, PipeOptions.Asynchronous);
                using var client = new NamedPipeClientStream(".", pipe, PipeDirection.InOut, PipeOptions.Asynchronous);
                var accept = server.WaitForConnectionAsync(ct);
                client.Connect(8000);
                accept.GetAwaiter().GetResult();
                client.WriteByte(0x4C);
                return Task.FromResult(Ok($"Named pipe {pipe}"));
            }

            // Trigger common Sysmon-visible activity
            var marker = Path.Combine(context.StateDir, $"sysmon_{_id}_{context.Marker}.txt");
            Directory.CreateDirectory(context.StateDir);
            File.WriteAllText(marker, "LDA sysmon probe");
            context.RegisterRollback(new RollbackAction { Type = "File", Target = marker, Marker = context.Marker });

            using var p = Process.Start(new ProcessStartInfo
            {
                FileName = Path.Combine(Environment.SystemDirectory, "cmd.exe"),
                Arguments = $"/c type \"{marker}\" & ping -n 1 127.0.0.1 >nul",
                UseShellExecute = false,
                CreateNoWindow = true
            });
            p?.WaitForExit(15_000);

            if (_id is 12 or 13)
            {
                var key = Microsoft.Win32.Registry.CurrentUser.CreateSubKey(@"Software\LDA\Marker");
                key?.SetValue("Probe", context.Marker);
                key?.Dispose();
            }

            return Task.FromResult(Ok($"Sysmon activity for ID {_id}", marker));
        }
    }
}
