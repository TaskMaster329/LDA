using System.Runtime.InteropServices;
using Lda.Core.Models;

namespace Lda.Generators.Helpers;

/// <summary>
/// Builds and drives a private LDA Lab MSI. It only writes HKLM\Software\LDALab
/// and never touches an already installed product such as 7-Zip or PuTTY.
/// </summary>
internal static class MsiLab
{
    public const string ProductCode = "{A7E2C1D4-5B18-4E0A-9C33-1D6F0A2B7E11}";

    private static readonly Mutex Gate = new(false, @"Local\LDA_MsiLab");

    public static string PackagePath =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "LDA", "LDALab.msi");

    public static void InstallFresh(GenerationContext ctx, bool registerRollback)
    {
        WithPackage(msi =>
        {
            Uninstall(msi, missingOk: true);
            var code = Install(msi);
            if (code is not (0 or 3010))
                throw new InvalidOperationException($"msiexec /i завершился с кодом {code}");
            if (registerRollback)
            {
                ctx.RegisterRollback(new RollbackAction
                {
                    Type = "Msi",
                    Target = ProductCode,
                    Marker = ctx.Marker
                });
            }
        });
    }

    public static void RepairAndChange()
    {
        WithPackage(msi =>
        {
            var installed = Install(msi);
            if (installed is not (0 or 3010 or 1638))
                throw new InvalidOperationException($"msiexec /i перед repair завершился с кодом {installed}");
            var repair = Exec($"/famus \"{msi}\" /qn /norestart");
            var change = Exec($"/i \"{msi}\" REINSTALL=ALL REINSTALLMODE=vomus /qn /norestart");
            if (repair is not (0 or 3010) && change is not (0 or 3010))
                throw new InvalidOperationException($"repair={repair}, change={change}");
        });
    }

    public static void Remove()
    {
        WithPackage(msi =>
        {
            var installed = Install(msi);
            if (installed is not (0 or 3010 or 1638))
                throw new InvalidOperationException($"msiexec /i перед удалением завершился с кодом {installed}");
            var code = Uninstall(msi, missingOk: false);
            if (code is not (0 or 3010 or 1605))
                throw new InvalidOperationException($"msiexec /x завершился с кодом {code}");
        });
    }

    private static void WithPackage(Action<string> body)
    {
        if (!Gate.WaitOne(TimeSpan.FromMinutes(4)))
            throw new TimeoutException("Другая операция MSI ещё выполняется");
        try
        {
            var msi = EnsurePackage();
            body(msi);
        }
        finally
        {
            Gate.ReleaseMutex();
        }
    }

    private static string EnsurePackage()
    {
        var path = PackagePath;
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        if (!File.Exists(path) || new FileInfo(path).Length < 4096)
            Build(path);
        var run = Path.Combine(Path.GetDirectoryName(path)!, "LDALab-run.msi");
        File.Copy(path, run, overwrite: true);
        return run;
    }

    private static void SetSummary(object summary, int index, object value)
    {
        summary.GetType().InvokeMember(
            "Property",
            System.Reflection.BindingFlags.PutDispProperty,
            null,
            summary,
            new[] { (object)index, value });
    }

    public static void Build(string path)
    {
        var installerType = Type.GetTypeFromProgID("WindowsInstaller.Installer")
            ?? throw new InvalidOperationException("WindowsInstaller.Installer недоступен");
        dynamic installer = Activator.CreateInstance(installerType)!;
        if (File.Exists(path)) File.Delete(path);
        dynamic db = installer.OpenDatabase(path, 3);

        void Sql(string sql)
        {
            dynamic view = db.OpenView(sql);
            view.Execute();
            view.Close();
        }

        Sql("CREATE TABLE `Property` (`Property` CHAR(72) NOT NULL, `Value` LONGCHAR NOT NULL LOCALIZABLE PRIMARY KEY `Property`)");
        Sql("CREATE TABLE `Directory` (`Directory` CHAR(72) NOT NULL, `Directory_Parent` CHAR(72), `DefaultDir` CHAR(255) NOT NULL LOCALIZABLE PRIMARY KEY `Directory`)");
        Sql("CREATE TABLE `Component` (`Component` CHAR(72) NOT NULL, `ComponentId` CHAR(38), `Directory_` CHAR(72) NOT NULL, `Attributes` SHORT NOT NULL, `Condition` CHAR(255), `KeyPath` CHAR(72) PRIMARY KEY `Component`)");
        Sql("CREATE TABLE `Feature` (`Feature` CHAR(38) NOT NULL, `Feature_Parent` CHAR(38), `Title` CHAR(64) LOCALIZABLE, `Description` CHAR(255) LOCALIZABLE, `Display` SHORT, `Level` SHORT NOT NULL, `Directory_` CHAR(72), `Attributes` SHORT NOT NULL PRIMARY KEY `Feature`)");
        Sql("CREATE TABLE `FeatureComponents` (`Feature_` CHAR(38) NOT NULL, `Component_` CHAR(72) NOT NULL PRIMARY KEY `Feature_`, `Component_`)");
        Sql("CREATE TABLE `Registry` (`Registry` CHAR(72) NOT NULL, `Root` SHORT NOT NULL, `Key` CHAR(255) NOT NULL LOCALIZABLE, `Name` CHAR(255) LOCALIZABLE, `Value` LONGCHAR LOCALIZABLE, `Component_` CHAR(72) NOT NULL PRIMARY KEY `Registry`)");
        Sql("CREATE TABLE `Media` (`DiskId` SHORT NOT NULL, `LastSequence` SHORT NOT NULL, `DiskPrompt` CHAR(64) LOCALIZABLE, `Cabinet` CHAR(255), `VolumeLabel` CHAR(32), `Source` CHAR(72) PRIMARY KEY `DiskId`)");
        Sql("CREATE TABLE `InstallExecuteSequence` (`Action` CHAR(72) NOT NULL, `Condition` CHAR(255), `Sequence` SHORT PRIMARY KEY `Action`)");
        Sql("CREATE TABLE `InstallUISequence` (`Action` CHAR(72) NOT NULL, `Condition` CHAR(255), `Sequence` SHORT PRIMARY KEY `Action`)");

        void Prop(string name, string value) =>
            Sql($"INSERT INTO `Property` (`Property`, `Value`) VALUES ('{name}', '{value}')");

        Prop("ProductCode", ProductCode);
        Prop("ProductName", "LDA Lab Package");
        Prop("ProductVersion", "1.0.0");
        Prop("Manufacturer", "LDA");
        Prop("ProductLanguage", "1033");
        Prop("UpgradeCode", "{B8F3D2E5-6C29-4F1B-8D44-2E701B3C8F22}");
        Prop("ALLUSERS", "1");
        Prop("ARPNOREMOVE", "0");
        Prop("ARPNOMODIFY", "0");

        Sql("INSERT INTO `Directory` (`Directory`, `Directory_Parent`, `DefaultDir`) VALUES ('TARGETDIR', NULL, 'SourceDir')");
        Sql("INSERT INTO `Directory` (`Directory`, `Directory_Parent`, `DefaultDir`) VALUES ('ProgramFiles64Folder', 'TARGETDIR', '.')");
        Sql("INSERT INTO `Directory` (`Directory`, `Directory_Parent`, `DefaultDir`) VALUES ('INSTALLDIR', 'ProgramFiles64Folder', 'LDALab')");

        Sql("INSERT INTO `Component` (`Component`, `ComponentId`, `Directory_`, `Attributes`, `Condition`, `KeyPath`) VALUES ('CmpReg', '{C9A4E3F6-7D30-401C-9E55-3F812C4D9044}', 'INSTALLDIR', 260, NULL, 'RegMarker')");
        Sql("INSERT INTO `Registry` (`Registry`, `Root`, `Key`, `Name`, `Value`, `Component_`) VALUES ('RegMarker', 2, 'Software\\LDALab', 'Installed', '1', 'CmpReg')");
        Sql("INSERT INTO `Feature` (`Feature`, `Feature_Parent`, `Title`, `Description`, `Display`, `Level`, `Directory_`, `Attributes`) VALUES ('Main', NULL, 'LDA Lab', 'LDA lab package', 1, 1, 'INSTALLDIR', 0)");
        Sql("INSERT INTO `FeatureComponents` (`Feature_`, `Component_`) VALUES ('Main', 'CmpReg')");
        Sql("INSERT INTO `Media` (`DiskId`, `LastSequence`, `DiskPrompt`, `Cabinet`, `VolumeLabel`, `Source`) VALUES (1, 0, NULL, NULL, NULL, NULL)");

        void Seq(string table, string action, int sequence) =>
            Sql($"INSERT INTO `{table}` (`Action`, `Condition`, `Sequence`) VALUES ('{action}', NULL, {sequence})");

        foreach (var (action, sequence) in new (string, int)[]
        {
            ("CostInitialize", 800),
            ("FileCost", 900),
            ("CostFinalize", 1000),
            ("InstallValidate", 1400),
            ("InstallInitialize", 1500),
            ("ProcessComponents", 1600),
            ("UnpublishFeatures", 1800),
            ("RemoveRegistryValues", 2600),
            ("WriteRegistryValues", 5000),
            ("RegisterUser", 6000),
            ("RegisterProduct", 6100),
            ("PublishFeatures", 6300),
            ("PublishProduct", 6400),
            ("InstallFinalize", 6600)
        })
            Seq("InstallExecuteSequence", action, sequence);

        Seq("InstallUISequence", "CostInitialize", 800);
        Seq("InstallUISequence", "FileCost", 900);
        Seq("InstallUISequence", "CostFinalize", 1000);
        Seq("InstallUISequence", "ExecuteAction", 1300);

        dynamic summary = db.SummaryInformation(20);
        SetSummary(summary, 1, 1252);
        SetSummary(summary, 2, "LDA Lab");
        SetSummary(summary, 3, "LDA Lab Package");
        SetSummary(summary, 4, "LDA");
        SetSummary(summary, 7, "x64;1033");
        SetSummary(summary, 9, "{" + Guid.NewGuid().ToString().ToUpperInvariant() + "}");
        SetSummary(summary, 14, 200);
        SetSummary(summary, 15, 2);
        summary.Persist();
        db.Commit();
        Marshal.FinalReleaseComObject(summary);
        Marshal.FinalReleaseComObject(db);
        Marshal.FinalReleaseComObject(installer);
        GC.Collect();
        GC.WaitForPendingFinalizers();
    }

    private static int Install(string msi) => Exec($"/i \"{msi}\" /qn /norestart");

    private static int Uninstall(string msi, bool missingOk)
    {
        var code = Exec($"/x \"{msi}\" /qn /norestart");
        if (missingOk && code == 1605) return 0;
        return code;
    }

    private static int Exec(string args)
    {
        for (var attempt = 0; attempt < 4; attempt++)
        {
            var code = NativeHelpers.Run("msiexec.exe", args);
            if (code != 1618) return code;
            Thread.Sleep(1500);
        }
        return 1618;
    }
}
