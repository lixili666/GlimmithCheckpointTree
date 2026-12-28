// CheckpointTree Setup — self-contained one-click installer for The Artisan of Glimmith.
//
// The EXE embeds payload.zip (UE4SS 4.0.0 runtime + CheckpointTree mod) as a managed resource.
// GUI: run Setup.exe and click "一键安装".  CLI (for automation): Setup.exe --silent --game-dir=...
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("CheckpointTree Setup")]
[assembly: AssemblyProduct("CheckpointTree")]
[assembly: AssemblyDescription("One-click installer for the CheckpointTree mod for The Artisan of Glimmith")]
[assembly: AssemblyCompany("lixili666")]
[assembly: AssemblyVersion("1.2.0.0")]
[assembly: AssemblyFileVersion("1.2.0.0")]
[assembly: AssemblyInformationalVersion("CheckpointTree 1.2.0 + UE4SS 4.0.0")]

internal class InstallException : Exception
{
    public InstallException(string message) : base(message) { }
}

internal class InstallResult
{
    public string Report = "";
    public string BackupPath = "";
    public bool CoreInstalled;
    public string ModsTxtPath = "";
    public string ModDir = "";
}

internal class UninstallResult
{
    public string Report = "";
    public string BackupTreesPath = "";
    public bool ModRemoved;
    public bool CoreRemoved;
    public string ModDir = "";
}

internal static class Installer
{
    private const string AppId = "4160210";
    private const string ModLine = "CheckpointTree : 1";

    public static string NormalizeGameDir(string dir)
    {
        if (string.IsNullOrWhiteSpace(dir)) return null;
        try
        {
            string p = Path.GetFullPath(dir.Trim().Trim('"'));
            if (File.Exists(Path.Combine(p, "Geri.exe")) && File.Exists(Path.Combine(p, "Geri", "Binaries", "Win64", "Geri-Win64-Shipping.exe")))
                return p;
            if (File.Exists(Path.Combine(p, "Geri", "Binaries", "Win64", "Geri-Win64-Shipping.exe")))
            {
                DirectoryInfo d = new DirectoryInfo(p);
                for (int i = 0; i < 3 && d.Parent != null; i++) d = d.Parent;
                if (File.Exists(Path.Combine(d.FullName, "Geri.exe"))) return d.FullName;
            }
            if (File.Exists(Path.Combine(p, "Geri-Win64-Shipping.exe")))
            {
                DirectoryInfo d = new DirectoryInfo(p);
                for (int i = 0; i < 3 && d.Parent != null; i++) d = d.Parent;
                if (File.Exists(Path.Combine(d.FullName, "Geri.exe"))) return d.FullName;
            }
        }
        catch { }
        return null;
    }

    private static string SteamRoot()
    {
        string[] keys = new string[]
        {
            @"Software\Valve\Steam",
            @"SOFTWARE\WOW6432Node\Valve\Steam",
            @"SOFTWARE\Valve\Steam"
        };
        foreach (string key in keys)
        {
            try
            {
                using (RegistryKey k = Registry.CurrentUser.OpenSubKey(key))
                {
                    if (k != null)
                    {
                        object v = k.GetValue("SteamPath");
                        if (v != null && Directory.Exists(v.ToString())) return v.ToString().Replace('/', '\\');
                    }
                }
                using (RegistryKey k = Registry.LocalMachine.OpenSubKey(key))
                {
                    if (k != null)
                    {
                        object v = k.GetValue("InstallPath");
                        if (v != null && Directory.Exists(v.ToString())) return v.ToString().Replace('/', '\\');
                    }
                }
            }
            catch { }
        }
        return null;
    }

    public static string FindGameDir()
    {
        string steam = SteamRoot();
        if (string.IsNullOrEmpty(steam)) return null;
        List<string> libraries = new List<string>();
        libraries.Add(Path.Combine(steam, "steamapps"));
        try
        {
            string vdf = Path.Combine(steam, "steamapps", "libraryfolders.vdf");
            if (File.Exists(vdf))
            {
                string text = File.ReadAllText(vdf);
                foreach (Match m in Regex.Matches(text, "\"path\"\\s+\"([^\"]+)\""))
                {
                    string path = m.Groups[1].Value.Replace("\\\\", "\\").Replace("\\/", "/");
                    string lib = Path.Combine(path, "steamapps");
                    if (!libraries.Contains(lib)) libraries.Add(lib);
                }
            }
        }
        catch { }
        foreach (string lib in libraries)
        {
            try
            {
                string manifest = Path.Combine(lib, "appmanifest_" + AppId + ".acf");
                if (!File.Exists(manifest)) continue;
                Match m = Regex.Match(File.ReadAllText(manifest), "\"installdir\"\\s+\"([^\"]+)\"");
                if (!m.Success) continue;
                string candidate = Path.Combine(lib, "common", m.Groups[1].Value);
                string good = NormalizeGameDir(candidate);
                if (good != null) return good;
            }
            catch { }
        }
        return null;
    }

    public static bool IsGameRunning()
    {
        return Process.GetProcessesByName("Geri-Win64-Shipping").Length > 0 || Process.GetProcessesByName("Geri").Length > 0;
    }

    public static string Describe(string gameDir, bool forceCore)
    {
        if (string.IsNullOrEmpty(gameDir)) return "未自动找到游戏。请点击“浏览...”选择包含 Geri.exe 的游戏文件夹。";
        string win64 = Path.Combine(gameDir, "Geri", "Binaries", "Win64");
        string ue4ss = Path.Combine(win64, "ue4ss");
        bool hasCore = File.Exists(Path.Combine(ue4ss, "UE4SS.dll"));
        bool hasProxy = File.Exists(Path.Combine(win64, "dwmapi.dll"));
        StringBuilder sb = new StringBuilder();
        sb.AppendLine("游戏目录已就绪。");
        if (!hasCore && !hasProxy)
            sb.AppendLine("UE4SS：未检测到，将安装内置的 UE4SS 4.0.0。");
        else if (forceCore)
            sb.AppendLine("UE4SS：将覆盖/修复核心文件为内置 4.0.0（保留 Mods 与其他 Mod）。");
        else if (hasCore)
            sb.AppendLine("UE4SS：检测到已安装，将保留现有核心文件与其他 Mod（如需修复可勾选下方选项）。");
        else
            sb.AppendLine("检测到已有 dwmapi.dll 但没有 UE4SS。请确认是否与其他 Mod 冲突，必要时勾选下方“强制覆盖/修复”。");
        sb.AppendLine("CheckpointTree：将安装/更新到 ue4ss\\Mods\\CheckpointTree；已有 trees 中的存档树会保留。");
        sb.AppendLine("点击“一键安装”开始。安装前会先备份存档。");
        sb.AppendLine("卸载：“一键卸载”会移除 CheckpointTree 并自动备份存档树；若 UE4SS 由本安装器全新安装且没有其他 Mod，会一并清理 UE4SS 与 dwmapi.dll。");
        return sb.ToString();
    }

    private static string TimeStamp()
    {
        return DateTime.Now.ToString("yyyyMMdd-HHmmss");
    }

    private static void CopyDirectory(string source, string destination)
    {
        Directory.CreateDirectory(destination);
        foreach (string file in Directory.GetFiles(source))
        {
            string target = Path.Combine(destination, Path.GetFileName(file));
            File.Copy(file, target, true);
        }
        foreach (string dir in Directory.GetDirectories(source))
        {
            CopyDirectory(dir, Path.Combine(destination, Path.GetFileName(dir)));
        }
    }

    private static string UniquePath(string path)
    {
        if (!Directory.Exists(path) && !File.Exists(path)) return path;
        int n = 2;
        while (Directory.Exists(path + "-" + n) || File.Exists(path + "-" + n)) n++;
        return path + "-" + n;
    }

    private static void ExtractPayload(string tempDir, string log)
    {
        using (Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream("payload.zip"))
        {
            if (s == null) throw new InstallException("安装包内部负载缺失（payload.zip）。");
            using (ZipArchive zip = new ZipArchive(s, ZipArchiveMode.Read))
            {
                string root = Path.GetFullPath(tempDir) + Path.DirectorySeparatorChar;
                foreach (ZipArchiveEntry entry in zip.Entries)
                {
                    string rel = entry.FullName.Replace('/', Path.DirectorySeparatorChar);
                    string target = Path.GetFullPath(Path.Combine(tempDir, rel));
                    if (!target.StartsWith(root, StringComparison.OrdinalIgnoreCase))
                        throw new InstallException("安装包负载路径异常：" + entry.FullName);
                    if (entry.Name.Length == 0)
                    {
                        Directory.CreateDirectory(target);
                    }
                    else
                    {
                        Directory.CreateDirectory(Path.GetDirectoryName(target));
                        entry.ExtractToFile(target, true);
                    }
                }
            }
        }
    }

    public static InstallResult Install(string gameDir, bool backup, bool forceCore, string log)
    {
        gameDir = NormalizeGameDir(gameDir);
        if (gameDir == null) throw new InstallException("不是有效的游戏目录（需要包含 Geri.exe 与 Geri\\Binaries\\Win64\\Geri-Win64-Shipping.exe）。");
        if (IsGameRunning()) throw new InstallException("游戏正在运行。请先退出《The Artisan of Glimmith》，然后重新运行安装器。");

        string win64 = Path.Combine(gameDir, "Geri", "Binaries", "Win64");
        string ue4ssDir = Path.Combine(win64, "ue4ss");
        string modsDir = Path.Combine(ue4ssDir, "Mods");
        string modDir = Path.Combine(modsDir, "CheckpointTree");
        StringBuilder report = new StringBuilder();
        InstallResult result = new InstallResult();
        result.ModDir = modDir;

        string tempDir = Path.Combine(Path.GetTempPath(), "CheckpointTree-setup-" + Guid.NewGuid().ToString("N").Substring(0, 8));
        try
        {
            Directory.CreateDirectory(tempDir);
            ExtractPayload(tempDir, log);
            string payload = Path.Combine(tempDir, "payload");
            string payloadMod = Path.Combine(payload, "mod", "CheckpointTree");
            if (!File.Exists(Path.Combine(payloadMod, "Scripts", "main.lua")) || !File.Exists(Path.Combine(payloadMod, "Scripts", "cp_native.dll")))
                throw new InstallException("安装包内部 Mod 文件不完整。");
            if (!File.Exists(Path.Combine(payload, "dwmapi.dll")) || !File.Exists(Path.Combine(payload, "ue4ss", "UE4SS.dll")))
                throw new InstallException("安装包内部 UE4SS 文件不完整。");

            string stamp = TimeStamp();
            string backupRoot = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Geri", "Saved");

            if (backup)
            {
                string saves = Path.Combine(backupRoot, "SaveGames");
                if (Directory.Exists(saves))
                {
                    string b = UniquePath(Path.Combine(backupRoot, "SaveGames-CheckpointTree-backup-" + stamp));
                    CopyDirectory(saves, b);
                    result.BackupPath = b;
                    report.AppendLine("已备份游戏存档到：" + b);
                }
                else report.AppendLine("未找到游戏存档目录，跳过存档备份。");
            }

            bool hasCore = File.Exists(Path.Combine(ue4ssDir, "UE4SS.dll"));
            bool hasProxy = File.Exists(Path.Combine(win64, "dwmapi.dll"));
            bool freshCoreInstall = !hasCore && !hasProxy;
            bool installCore = false;
            if (!hasCore && !hasProxy) installCore = true;
            else if (forceCore) installCore = true;
            else if (!hasCore && hasProxy)
                throw new InstallException("检测到已有的 dwmapi.dll 但没有 UE4SS。为避免破坏其他 Mod，安装已停止；如确认要使用本安装器内置的 UE4SS 4.0.0，请勾选“强制覆盖/修复 UE4SS 核心文件”后重试。");
            else report.AppendLine("检测到已有 UE4SS：保留现有加载器核心、设置与其他 Mod。");

            if (installCore)
            {
                if (forceCore && (hasCore || hasProxy))
                {
                    string coreBackup = UniquePath(Path.Combine(backupRoot, "CheckpointTreeBackups", "UE4SS-core-" + stamp));
                    Directory.CreateDirectory(coreBackup);
                    if (File.Exists(Path.Combine(win64, "dwmapi.dll"))) File.Copy(Path.Combine(win64, "dwmapi.dll"), Path.Combine(coreBackup, "dwmapi.dll"), true);
                    if (File.Exists(Path.Combine(ue4ssDir, "UE4SS.dll"))) File.Copy(Path.Combine(ue4ssDir, "UE4SS.dll"), Path.Combine(coreBackup, "UE4SS.dll"), true);
                    if (File.Exists(Path.Combine(ue4ssDir, "UE4SS-settings.ini"))) File.Copy(Path.Combine(ue4ssDir, "UE4SS-settings.ini"), Path.Combine(coreBackup, "UE4SS-settings.ini"), true);
                    report.AppendLine("已备份原 UE4SS 核心到：" + coreBackup);
                }
                Directory.CreateDirectory(ue4ssDir);
                File.Copy(Path.Combine(payload, "dwmapi.dll"), Path.Combine(win64, "dwmapi.dll"), true);
                File.Copy(Path.Combine(payload, "ue4ss", "UE4SS.dll"), Path.Combine(ue4ssDir, "UE4SS.dll"), true);
                File.Copy(Path.Combine(payload, "ue4ss", "UE4SS-settings.ini"), Path.Combine(ue4ssDir, "UE4SS-settings.ini"), true);
                File.Copy(Path.Combine(payload, "ue4ss", "LICENSE"), Path.Combine(ue4ssDir, "LICENSE"), true);
                result.CoreInstalled = true;
                report.AppendLine("已安装内置 UE4SS 4.0.0 核心。");
                if (freshCoreInstall)
                {
                    string marker = Path.Combine(ue4ssDir, "CheckpointTreeSetup.manifest");
                    File.WriteAllText(marker, "core_installed_by_setup=1\r\ninstalled_at=" + DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "\r\n", new UTF8Encoding(false));
                    report.AppendLine("已记录安装器管理标记（一键卸载时可安全清理内置 UE4SS）。");
                }
            }

            Directory.CreateDirectory(modsDir);
            Directory.CreateDirectory(Path.Combine(modDir, "Scripts"));
            CopyDirectory(Path.Combine(payloadMod, "Scripts"), Path.Combine(modDir, "Scripts"));
            Directory.CreateDirectory(Path.Combine(modDir, "trees"));
            Directory.CreateDirectory(Path.Combine(modDir, "bridge"));
            if (!File.Exists(Path.Combine(modDir, "Scripts", "main.lua")) || !File.Exists(Path.Combine(modDir, "Scripts", "cp_native.dll")))
                throw new InstallException("Mod 文件复制失败，请确认游戏目录可写，必要时以管理员身份运行安装器。");
            report.AppendLine("已安装/更新 CheckpointTree 到：" + modDir);

            string modsTxt = Path.Combine(modsDir, "mods.txt");
            result.ModsTxtPath = modsTxt;
            List<string> lines = new List<string>();
            if (File.Exists(modsTxt))
            {
                string modsBackup = UniquePath(modsTxt + ".CheckpointTree-backup-" + stamp);
                File.Copy(modsTxt, modsBackup, true);
                report.AppendLine("已备份原 mods.txt 到：" + modsBackup);
                foreach (string line in File.ReadAllLines(modsTxt))
                {
                    string trimmed = line.Trim();
                    if (Regex.IsMatch(trimmed, "^CheckpointTree\\s*:", RegexOptions.IgnoreCase)) continue;
                    lines.Add(line);
                }
            }
            while (lines.Count > 0 && lines[lines.Count - 1].Trim().Length == 0) lines.RemoveAt(lines.Count - 1);
            lines.Add(ModLine);
            File.WriteAllLines(modsTxt, lines.ToArray(), new UTF8Encoding(false));
            report.AppendLine("已确保 mods.txt 包含：" + ModLine);

            report.AppendLine();
            report.AppendLine("安装完成！");
            report.AppendLine("游戏目录：" + gameDir);
            report.AppendLine("请从 Steam 启动游戏，进入任意谜题即可看到三个按钮。");
            report.AppendLine("存档树将保存在：" + Path.Combine(modDir, "trees"));
            result.Report = report.ToString();
            AppendLog(report.ToString(), log);
            return result;
        }
        finally
        {
            try { Directory.Delete(tempDir, true); } catch { }
        }
    }

    public static UninstallResult Uninstall(string gameDir, string log)
    {
        gameDir = NormalizeGameDir(gameDir);
        if (gameDir == null) throw new InstallException("不是有效的游戏目录（需要包含 Geri.exe 与 Geri\\Binaries\\Win64\\Geri-Win64-Shipping.exe）。");
        if (IsGameRunning()) throw new InstallException("游戏正在运行。请先退出《The Artisan of Glimmith》，然后重新运行卸载。");

        string win64 = Path.Combine(gameDir, "Geri", "Binaries", "Win64");
        string ue4ssDir = Path.Combine(win64, "ue4ss");
        string modsDir = Path.Combine(ue4ssDir, "Mods");
        string modDir = Path.Combine(modsDir, "CheckpointTree");
        string modsTxt = Path.Combine(modsDir, "mods.txt");
        string marker = Path.Combine(ue4ssDir, "CheckpointTreeSetup.manifest");

        bool modExists = Directory.Exists(modDir);
        bool markerOwned = false;
        if (File.Exists(marker))
        {
            try { markerOwned = File.ReadAllText(marker).Contains("core_installed_by_setup=1"); }
            catch { }
        }
        if (!modExists && !markerOwned)
            throw new InstallException("没有找到由本安装器安装的 CheckpointTree 或 UE4SS，无需卸载。");

        StringBuilder report = new StringBuilder();
        UninstallResult result = new UninstallResult();
        result.ModDir = modDir;
        string stamp = TimeStamp();
        string backupRoot = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Geri", "Saved");

        // Always keep the player's checkpoint trees before removing the mod folder.
        string trees = Path.Combine(modDir, "trees");
        if (Directory.Exists(trees))
        {
            string[] treeFiles = Directory.GetFiles(trees, "*", SearchOption.AllDirectories);
            if (treeFiles.Length > 0)
            {
                string treeBackup = UniquePath(Path.Combine(backupRoot, "CheckpointTreeTrees-backup-" + stamp));
                CopyDirectory(trees, treeBackup);
                result.BackupTreesPath = treeBackup;
                report.AppendLine("已备份存档树到：" + treeBackup);
            }
            else report.AppendLine("trees 文件夹为空，没有需要备份的存档树。");
        }
        else report.AppendLine("未找到 CheckpointTree\\trees，跳过存档树备份。");

        if (File.Exists(modsTxt))
        {
            string modsBackup = UniquePath(modsTxt + ".CheckpointTree-backup-" + stamp);
            File.Copy(modsTxt, modsBackup, true);
            List<string> kept = new List<string>();
            foreach (string line in File.ReadAllLines(modsTxt))
            {
                string trimmed = line.Trim();
                if (Regex.IsMatch(trimmed, "^CheckpointTree\\s*:", RegexOptions.IgnoreCase)) continue;
                kept.Add(line);
            }
            while (kept.Count > 0 && kept[kept.Count - 1].Trim().Length == 0) kept.RemoveAt(kept.Count - 1);
            File.WriteAllLines(modsTxt, kept.ToArray(), new UTF8Encoding(false));
            report.AppendLine("已从 mods.txt 移除 CheckpointTree 配置（原文件已备份到：" + modsBackup + "）。");
        }

        // Be conservative: keep UE4SS if any other mod folder/config/enabled entry exists.
        bool otherMods = false;
        if (File.Exists(modsTxt))
        {
            foreach (string line in File.ReadAllLines(modsTxt))
            {
                string trimmed = line.Trim();
                if (trimmed.Length == 0 || trimmed.StartsWith("#") || trimmed.StartsWith(";") || trimmed.StartsWith("//")) continue;
                if (trimmed.IndexOf(':') >= 0) { otherMods = true; break; }
            }
        }
        if (Directory.Exists(modsDir))
        {
            foreach (string dir in Directory.GetDirectories(modsDir))
            {
                if (!string.Equals(Path.GetFileName(dir), "CheckpointTree", StringComparison.OrdinalIgnoreCase))
                {
                    otherMods = true;
                    break;
                }
            }
        }
        string enabledTxt = Path.Combine(modsDir, "enabled.txt");
        if (!otherMods && File.Exists(enabledTxt))
        {
            foreach (string line in File.ReadAllLines(enabledTxt))
            {
                string trimmed = line.Trim();
                if (trimmed.Length == 0 || trimmed.StartsWith("#") || trimmed.StartsWith(";") || trimmed.StartsWith("//")) continue;
                if (!Regex.IsMatch(trimmed, "^CheckpointTree\\s*:", RegexOptions.IgnoreCase)) { otherMods = true; break; }
            }
        }

        if (modExists)
        {
            Directory.Delete(modDir, true);
            result.ModRemoved = true;
            report.AppendLine("已移除 CheckpointTree Mod：" + modDir);
        }

        if (markerOwned && !otherMods)
        {
            string dwmapi = Path.Combine(win64, "dwmapi.dll");
            if (File.Exists(dwmapi)) File.Delete(dwmapi);
            if (Directory.Exists(ue4ssDir)) Directory.Delete(ue4ssDir, true);
            result.CoreRemoved = true;
            report.AppendLine("未检测到其他 UE4SS Mod，且 UE4SS 由本安装器全新安装：已一并移除 ue4ss 文件夹与 dwmapi.dll，游戏目录恢复干净。");
        }
        else if (markerOwned && otherMods)
        {
            report.AppendLine("检测到其他 UE4SS Mod：保留 UE4SS 核心、dwmapi.dll 与其他 Mod，仅移除 CheckpointTree。");
        }
        else if (!markerOwned)
        {
            if (File.Exists(Path.Combine(ue4ssDir, "UE4SS.dll")))
                report.AppendLine("检测到非本安装器全新安装的 UE4SS：保留现有 UE4SS、设置与其他 Mod，仅移除 CheckpointTree。");
            else
                report.AppendLine("未检测到由本安装器安装的 UE4SS 核心，保留现有文件。");
        }

        report.AppendLine();
        report.AppendLine("卸载完成！");
        if (result.BackupTreesPath.Length > 0) report.AppendLine("存档树备份在：" + result.BackupTreesPath);
        report.AppendLine("游戏存档文件未被修改。");
        result.Report = report.ToString();
        AppendLog(report.ToString(), log);
        return result;
    }

    private static void AppendLog(string report, string log)
    {
        try
        {
            if (!string.IsNullOrEmpty(log))
            {
                string dir = Path.GetDirectoryName(Path.GetFullPath(log));
                if (!Directory.Exists(dir)) Directory.CreateDirectory(dir);
                File.AppendAllText(log, "[" + DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "]\r\n" + report + "\r\n", new UTF8Encoding(false));
            }
        }
        catch { }
    }

    public static void TryWriteDefaultLog(string text)
    {
        try
        {
            string dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Geri", "Saved");
            if (Directory.Exists(dir))
                File.AppendAllText(Path.Combine(dir, "CheckpointTreeInstaller.log"), "[" + DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "]\r\n" + text + "\r\n", new UTF8Encoding(false));
        }
        catch { }
    }

    public static int RunSilent(string[] args)
    {
        string gameDir = null, log = null;
        bool backup = true, forceCore = false, uninstall = false;
        foreach (string a in args)
        {
            if (a.StartsWith("--game-dir=", StringComparison.OrdinalIgnoreCase)) gameDir = a.Substring("--game-dir=".Length).Trim('"');
            else if (a.StartsWith("--log=", StringComparison.OrdinalIgnoreCase)) log = a.Substring("--log=".Length).Trim('"');
            else if (a.Equals("--force-core", StringComparison.OrdinalIgnoreCase)) forceCore = true;
            else if (a.Equals("--no-backup", StringComparison.OrdinalIgnoreCase)) backup = false;
            else if (a.Equals("--uninstall", StringComparison.OrdinalIgnoreCase)) uninstall = true;
        }
        try
        {
            if (string.IsNullOrEmpty(gameDir)) gameDir = FindGameDir();
            gameDir = NormalizeGameDir(gameDir);
            if (gameDir == null) throw new InstallException("Game directory not found. Pass --game-dir=<path>.");
            if (uninstall)
            {
                UninstallResult ur = Uninstall(gameDir, log);
                return ur.Report.Length > 0 ? 0 : 1;
            }
            else
            {
                InstallResult r = Install(gameDir, backup, forceCore, log);
                return r.Report.Length == 0 ? 1 : 0;
            }
        }
        catch (Exception ex)
        {
            string msg = (uninstall ? "UNINSTALL FAILED: " : "INSTALL FAILED: ") + ex.Message;
            try { if (!string.IsNullOrEmpty(log)) File.AppendAllText(log, msg + "\r\n", new UTF8Encoding(false)); } catch { }
            return 1;
        }
    }
}

internal class InstallerForm : Form
{
    private TextBox txtGame;
    private TextBox txtStatus;
    private Button btnBrowse;
    private Button btnInstall;
    private Button btnUninstall;
    private Button btnExit;
    private CheckBox chkBackup;
    private CheckBox chkForce;
    private Label lblHeader;
    private Label lblSub;
    private Label lblPath;
    private Label lblFooter;

    public InstallerForm(string[] args)
    {
        Text = "CheckpointTree 一键安装 / 卸载 v1.2.0";
        ClientSize = new Size(640, 448);
        StartPosition = FormStartPosition.CenterScreen;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = true;
        BackColor = Color.FromArgb(250, 244, 232);
        ForeColor = Color.FromArgb(45, 38, 30);
        Font = new Font("Microsoft YaHei UI", 9F, FontStyle.Regular);
        AutoScaleMode = AutoScaleMode.Dpi;

        lblHeader = new Label();
        lblHeader.Text = "CheckpointTree 存档树 Mod · 一键安装 / 卸载";
        lblHeader.Font = new Font("Microsoft YaHei UI", 16F, FontStyle.Bold);
        lblHeader.AutoSize = true;
        lblHeader.Location = new Point(24, 18);
        Controls.Add(lblHeader);

        lblSub = new Label();
        lblSub.Text = "适用于《The Artisan of Glimmith》Steam Windows 版 · 安装包内置 UE4SS 4.0.0";
        lblSub.AutoSize = true;
        lblSub.ForeColor = Color.FromArgb(110, 90, 65);
        lblSub.Location = new Point(27, 58);
        Controls.Add(lblSub);

        lblPath = new Label();
        lblPath.Text = "游戏目录";
        lblPath.AutoSize = true;
        lblPath.Location = new Point(24, 94);
        Controls.Add(lblPath);

        txtGame = new TextBox();
        txtGame.Location = new Point(24, 116);
        txtGame.Size = new Size(472, 27);
        txtGame.ReadOnly = true;
        txtGame.BackColor = Color.White;
        Controls.Add(txtGame);

        btnBrowse = new Button();
        btnBrowse.Text = "浏览...";
        btnBrowse.Location = new Point(508, 114);
        btnBrowse.Size = new Size(92, 30);
        btnBrowse.Click += new EventHandler(OnBrowse);
        Controls.Add(btnBrowse);

        txtStatus = new TextBox();
        txtStatus.Location = new Point(24, 164);
        txtStatus.Size = new Size(576, 126);
        txtStatus.Multiline = true;
        txtStatus.ReadOnly = true;
        txtStatus.ScrollBars = ScrollBars.Vertical;
        txtStatus.BackColor = Color.FromArgb(255, 251, 242);
        txtStatus.BorderStyle = BorderStyle.FixedSingle;
        Controls.Add(txtStatus);

        chkBackup = new CheckBox();
        chkBackup.Text = "安装前自动备份游戏存档（推荐）";
        chkBackup.AutoSize = true;
        chkBackup.Checked = true;
        chkBackup.Location = new Point(24, 305);
        Controls.Add(chkBackup);

        chkForce = new CheckBox();
        chkForce.Text = "强制覆盖/修复 UE4SS 核心文件（保留其他 Mod 与存档树）";
        chkForce.AutoSize = true;
        chkForce.Checked = false;
        chkForce.Location = new Point(24, 331);
        chkForce.CheckedChanged += new EventHandler(OnForceChanged);
        Controls.Add(chkForce);

        btnInstall = new Button();
        btnInstall.Text = "一键安装";
        btnInstall.Location = new Point(24, 364);
        btnInstall.Size = new Size(170, 40);
        btnInstall.Font = new Font("Microsoft YaHei UI", 11F, FontStyle.Bold);
        btnInstall.BackColor = Color.FromArgb(231, 208, 164);
        btnInstall.FlatStyle = FlatStyle.Flat;
        btnInstall.FlatAppearance.BorderColor = Color.FromArgb(110, 80, 45);
        btnInstall.Click += new EventHandler(OnInstall);
        Controls.Add(btnInstall);

        btnUninstall = new Button();
        btnUninstall.Text = "一键卸载";
        btnUninstall.Location = new Point(206, 364);
        btnUninstall.Size = new Size(140, 40);
        btnUninstall.Font = new Font("Microsoft YaHei UI", 10.5F, FontStyle.Bold);
        btnUninstall.BackColor = Color.FromArgb(232, 196, 178);
        btnUninstall.FlatStyle = FlatStyle.Flat;
        btnUninstall.FlatAppearance.BorderColor = Color.FromArgb(120, 65, 50);
        btnUninstall.Click += new EventHandler(OnUninstall);
        Controls.Add(btnUninstall);

        btnExit = new Button();
        btnExit.Text = "退出";
        btnExit.Location = new Point(500, 364);
        btnExit.Size = new Size(100, 40);
        btnExit.Click += new EventHandler(delegate(object sender, EventArgs e) { Close(); });
        Controls.Add(btnExit);

        lblFooter = new Label();
        lblFooter.Text = "v1.2.0 · github.com/lixili666/GlimmithCheckpointTree";
        lblFooter.AutoSize = true;
        lblFooter.Font = new Font("Microsoft YaHei UI", 8.5F, FontStyle.Regular);
        lblFooter.ForeColor = Color.FromArgb(130, 110, 85);
        lblFooter.Location = new Point(24, 418);
        Controls.Add(lblFooter);

        string initial = null;
        foreach (string a in args)
        {
            if (a.StartsWith("--game-dir=", StringComparison.OrdinalIgnoreCase)) initial = a.Substring("--game-dir=".Length).Trim('"');
        }
        if (initial == null) initial = Installer.FindGameDir();
        string normalized = Installer.NormalizeGameDir(initial);
        if (normalized != null)
        {
            txtGame.Text = normalized;
            RefreshStatus();
        }
        else
        {
            txtStatus.Text = Installer.Describe(null, false);
        }
    }

    private void RefreshStatus()
    {
        string game = Installer.NormalizeGameDir(txtGame.Text);
        txtStatus.Text = Installer.Describe(game, chkForce.Checked);
    }

    private void OnForceChanged(object sender, EventArgs e)
    {
        RefreshStatus();
    }

    private void OnBrowse(object sender, EventArgs e)
    {
        using (FolderBrowserDialog dlg = new FolderBrowserDialog())
        {
            dlg.Description = "选择《The Artisan of Glimmith》的游戏文件夹（其中包含 Geri.exe）";
            dlg.ShowNewFolderButton = false;
            if (!string.IsNullOrEmpty(txtGame.Text) && Directory.Exists(txtGame.Text)) dlg.SelectedPath = txtGame.Text;
            if (dlg.ShowDialog(this) == DialogResult.OK)
            {
                string normalized = Installer.NormalizeGameDir(dlg.SelectedPath);
                if (normalized == null)
                {
                    MessageBox.Show(this, "所选文件夹不是有效的游戏目录。\r\n请选择包含 Geri.exe 与 Geri\\Binaries\\Win64\\Geri-Win64-Shipping.exe 的文件夹。", "CheckpointTree", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                    return;
                }
                txtGame.Text = normalized;
                RefreshStatus();
            }
        }
    }

    private void OnInstall(object sender, EventArgs e)
    {
        string game = Installer.NormalizeGameDir(txtGame.Text);
        if (game == null)
        {
            MessageBox.Show(this, "请先选择有效的游戏目录（包含 Geri.exe）。", "CheckpointTree", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return;
        }
        if (Installer.IsGameRunning())
        {
            MessageBox.Show(this, "游戏正在运行。请先退出《The Artisan of Glimmith》，然后再点击“一键安装”。", "CheckpointTree", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return;
        }
        btnInstall.Enabled = false;
        btnUninstall.Enabled = false;
        btnBrowse.Enabled = false;
        btnExit.Enabled = false;
        chkBackup.Enabled = false;
        chkForce.Enabled = false;
        UseWaitCursor = true;
        txtStatus.Text = "正在安装，请稍候（复制 UE4SS 与 Mod，并备份存档）...";
        Application.DoEvents();
        try
        {
            InstallResult result = Installer.Install(game, chkBackup.Checked, chkForce.Checked, null);
            txtStatus.Text = result.Report;
            Installer.TryWriteDefaultLog(result.Report);
            MessageBox.Show(this, "安装完成！\r\n\r\n请从 Steam 启动游戏，进入任意谜题即可看到三个按钮。\r\n\r\n" + (string.IsNullOrEmpty(result.BackupPath) ? "" : "存档已备份到：\r\n" + result.BackupPath + "\r\n\r\n") + "存档树位置：\r\n" + Path.Combine(result.ModDir, "trees"), "CheckpointTree", MessageBoxButtons.OK, MessageBoxIcon.Information);
            btnInstall.Text = "重新安装 / 更新";
        }
        catch (Exception ex)
        {
            txtStatus.Text = "安装失败：\r\n" + ex.Message;
            Installer.TryWriteDefaultLog("INSTALL FAILED: " + ex.Message);
            MessageBox.Show(this, "安装失败：\r\n" + ex.Message, "CheckpointTree", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
        finally
        {
            UseWaitCursor = false;
            btnInstall.Enabled = true;
            btnUninstall.Enabled = true;
            btnBrowse.Enabled = true;
            btnExit.Enabled = true;
            chkBackup.Enabled = true;
            chkForce.Enabled = true;
        }
    }

    private void OnUninstall(object sender, EventArgs e)
    {
        string game = Installer.NormalizeGameDir(txtGame.Text);
        if (game == null)
        {
            MessageBox.Show(this, "请先选择有效的游戏目录（包含 Geri.exe）。", "CheckpointTree", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return;
        }
        if (Installer.IsGameRunning())
        {
            MessageBox.Show(this, "游戏正在运行。请先退出《The Artisan of Glimmith》，然后再点击“一键卸载”。", "CheckpointTree", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return;
        }
        string confirmText = "将卸载 CheckpointTree Mod，并在卸载前自动备份存档树。\r\n\r\n如果 UE4SS 是由本安装器全新安装且没有其他 Mod，也会一并移除 UE4SS 与 dwmapi.dll；若检测到其他 Mod，则只移除 CheckpointTree，保留现有 UE4SS。\r\n\r\n是否继续？";
        if (MessageBox.Show(this, confirmText, "CheckpointTree 一键卸载", MessageBoxButtons.YesNo, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
        btnInstall.Enabled = false;
        btnUninstall.Enabled = false;
        btnBrowse.Enabled = false;
        btnExit.Enabled = false;
        chkBackup.Enabled = false;
        chkForce.Enabled = false;
        UseWaitCursor = true;
        txtStatus.Text = "正在卸载，请稍候（备份存档树并移除 Mod）...";
        Application.DoEvents();
        try
        {
            UninstallResult result = Installer.Uninstall(game, null);
            txtStatus.Text = result.Report;
            Installer.TryWriteDefaultLog(result.Report);
            MessageBox.Show(this, result.Report, "CheckpointTree 一键卸载", MessageBoxButtons.OK, MessageBoxIcon.Information);
            btnInstall.Text = "一键安装";
        }
        catch (Exception ex)
        {
            txtStatus.Text = "卸载失败：\r\n" + ex.Message;
            Installer.TryWriteDefaultLog("UNINSTALL FAILED: " + ex.Message);
            MessageBox.Show(this, "卸载失败：\r\n" + ex.Message, "CheckpointTree", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
        finally
        {
            UseWaitCursor = false;
            btnInstall.Enabled = true;
            btnUninstall.Enabled = true;
            btnBrowse.Enabled = true;
            btnExit.Enabled = true;
            chkBackup.Enabled = true;
            chkForce.Enabled = true;
        }
    }
}

internal static class Program
{
    [STAThread]
    private static int Main(string[] args)
    {
        bool silent = false;
        foreach (string a in args)
        {
            if (a.Equals("--silent", StringComparison.OrdinalIgnoreCase) || a.Equals("/silent", StringComparison.OrdinalIgnoreCase)) silent = true;
        }
        if (silent) return Installer.RunSilent(args);

        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        Application.Run(new InstallerForm(args));
        return 0;
    }
}
