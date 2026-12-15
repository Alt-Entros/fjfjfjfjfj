using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Management;

namespace Ryoku.Settings
{
    sealed class Package { public string Key, Id, Name, Probe, Group; public bool WixOnly; public bool Ok; }

    /// lib\packages.ps1: every program the installer knows (the installer itself stays PowerShell)
    static class Packages
    {
        public static List<Package> All()
        {
            var la = Sys.Env("LOCALAPPDATA"); var win = Sys.Env("WINDIR");
            Package P(string key, string id, string name, string probe, string group, bool wix = false) => new Package { Key = key, Id = id, Name = name, Probe = probe, Group = group, WixOnly = wix };
            return new List<Package>
            {
                P("glazewm", "glzr-io.glazewm", "GlazeWM", @"C:\Program Files\glzr.io\GlazeWM\glazewm.exe", "core"),
                P("yasb", "AmN.yasb", "YASB", @"C:\Program Files\YASB\yasb.exe", "core"),
                P("starship", "Starship.Starship", "starship", "starship", "core"),
                P("fastfetch", "Fastfetch-cli.Fastfetch", "fastfetch", "fastfetch", "core"),
                P("terminal", "Microsoft.WindowsTerminal", "Windows Terminal", "wt", "core"),
                P("pwsh", "Microsoft.PowerShell", "PowerShell 7", @"C:\Program Files\PowerShell\7\pwsh.exe", "core", true),
                P("git", "Git.Git", "Git", "git", "core"),
                P("powertoys", "Microsoft.PowerToys", "PowerToys", Path.Combine(la, @"PowerToys\PowerToys.exe"), "extra"),
                P("windhawk", "RamenSoftware.Windhawk", "Windhawk", @"C:\Program Files\Windhawk\windhawk.exe", "extra"),
                P("neovim", "Neovim.Neovim", "Neovim", "nvim", "nvim"),
                P("ripgrep", "BurntSushi.ripgrep.MSVC", "ripgrep", "rg", "nvim"),
                P("fd", "sharkdp.fd", "fd", "fd", "nvim"),
                P("lazygit", "JesseDuffield.lazygit", "lazygit", "lazygit", "nvim"),
                P("node", "OpenJS.NodeJS.LTS", "Node.js LTS", "node", "nvim"),
                P("gcc", "BrechtSanders.WinLibs.POSIX.UCRT", "MinGW gcc (WinLibs)", "gcc", "nvim"),
                P("7zip", "7zip.7zip", "7-Zip", @"C:\Program Files\7-Zip\7z.exe", "nvim"),
                P("vcredist", "Microsoft.VCRedist.2015+.x64", "VC++ runtime", Path.Combine(win, @"System32\vcruntime140_1.dll"), "apps"),
                P("chrome", "Google.Chrome", "Google Chrome", @"C:\Program Files\Google\Chrome\Application\chrome.exe", "apps"),
                P("steam", "Valve.Steam", "Steam", @"C:\Program Files (x86)\Steam\steam.exe", "apps"),
                P("hiddify", "Hiddify.Next", "Hiddify", @"C:\Program Files\Hiddify\Hiddify.exe", "apps"),
                P("afterburner", "Guru3D.Afterburner", "MSI Afterburner", @"C:\Program Files (x86)\MSI Afterburner\MSIAfterburner.exe", "apps"),
                P("discord", "Discord.Discord", "Discord", Path.Combine(la, @"Discord\Update.exe"), "apps"),
                P("ayugram", "RadolynLabs.AyuGramDesktop", "AyuGram", "AyuGram", "apps"),
                P("docker", "Docker.DockerDesktop", "Docker Desktop", @"C:\Program Files\Docker\Docker\Docker Desktop.exe", "apps"),
                P("riot", "RiotGames.LeagueOfLegends.RU", "Riot Client (LeagueOfLegends.RU)", @"C:\Riot Games\Riot Client\RiotClientServices.exe", "apps"),
            };
        }

        public static bool Probe(Package p) => p.Probe.Contains("\\") ? File.Exists(p.Probe) || Directory.Exists(p.Probe) : Sys.Which(p.Probe) != null;

        public static bool FontsInstalled()
        {
            var dirs = new[] { Path.Combine(Sys.Env("LOCALAPPDATA"), @"Microsoft\Windows\Fonts"), Path.Combine(Sys.Env("WINDIR"), "Fonts") };
            foreach (var probe in new[] { "SpaceGrotesk*", "Fraunces*", "NotoSansJP*", "SpaceMonoNerdFont*" })
            {
                if (!dirs.Any(d => { try { return Directory.EnumerateFiles(d, probe).Any(); } catch { return false; } })) return false;
            }
            return true;
        }
    }

    sealed class Monitor { public int Index; public string Name, Device; public int W, H; public bool Primary; public string[] Workspaces = new string[0]; }
    sealed class OpenWindow { public string Process, Title, State; }

    static class Machine
    {
        public const string GlazeExe = @"C:\Program Files\glzr.io\GlazeWM\glazewm.exe";
        public const string GlazeCli = @"C:\Program Files\glzr.io\GlazeWM\cli\glazewm.exe";

        /// GlazeWM's own order (bind_to_monitor uses it), matched with Windows' device names (YASB uses those)
        public static List<Monitor> Monitors()
        {
            var friendly = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            try
            {
                using (var s = new ManagementObjectSearcher(@"root\wmi", "SELECT InstanceName, UserFriendlyName FROM WmiMonitorID"))
                    foreach (ManagementObject o in s.Get())
                    {
                        var parts = V.Str(o["InstanceName"]).Split('\\');
                        var name = new string(((ushort[])o["UserFriendlyName"] ?? new ushort[0]).Where(c => c != 0).Select(c => (char)c).ToArray()).Trim();
                        if (parts.Length > 1 && name.Length > 0) friendly[parts[1]] = name;
                    }
            }
            catch { }
            var screens = System.Windows.Forms.Screen.AllScreens.OrderBy(s => s.Bounds.X).ThenBy(s => s.Bounds.Y).ToList();
            var list = new List<Monitor>();
            object[] gm = null;
            if (File.Exists(GlazeCli))
            {
                var outp = Sys.Capture(GlazeCli, "query monitors", 3000);
                if (!string.IsNullOrEmpty(outp)) { try { gm = Json.Arr(Json.Parse(outp), "data", "monitors").ToArray(); } catch { } }
            }
            if (gm != null && gm.Length > 0)
            {
                int i = 0;
                foreach (var m in gm)
                {
                    int x = V.Int(Json.Get(m, "x")), y = V.Int(Json.Get(m, "y"));
                    var sc = screens.FirstOrDefault(s => s.Bounds.X == x && s.Bounds.Y == y) ?? (i < screens.Count ? screens[i] : null);
                    var hw = Json.Str(m, "hardwareId");
                    list.Add(new Monitor
                    {
                        Index = i, Name = friendly.TryGetValue(hw, out var fn) ? fn : hw.Length > 0 ? hw : $"Экран {i + 1}",
                        Device = sc?.DeviceName ?? "", W = V.Int(Json.Get(m, "width")), H = V.Int(Json.Get(m, "height")), Primary = sc?.Primary ?? false,
                        Workspaces = Json.Arr(m, "children").Select(c => Json.Str(c, "name")).ToArray()
                    });
                    i++;
                }
            }
            else
            {
                int i = 0;
                foreach (var sc in screens) list.Add(new Monitor { Index = i++, Name = $"Экран {i}", Device = sc.DeviceName, W = sc.Bounds.Width, H = sc.Bounds.Height, Primary = sc.Primary });
            }
            return list;
        }

        public static List<OpenWindow> OpenWindows()
        {
            var list = new List<OpenWindow>();
            if (File.Exists(GlazeCli))
            {
                var outp = Sys.Capture(GlazeCli, "query windows", 3000);
                if (!string.IsNullOrEmpty(outp))
                {
                    try
                    {
                        foreach (var w in Json.Arr(Json.Parse(outp), "data", "windows"))
                            list.Add(new OpenWindow { Process = Json.Str(w, "processName"), Title = Json.Str(w, "title"), State = Json.Str(w, "state", "type") });
                    }
                    catch { }
                }
            }
            if (list.Count == 0)
            {
                foreach (var p in Process.GetProcesses())
                {
                    try { if (!string.IsNullOrEmpty(p.MainWindowTitle)) list.Add(new OpenWindow { Process = p.ProcessName, Title = p.MainWindowTitle, State = "" }); } catch { }
                    p.Dispose();
                }
            }
            var skip = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { "yasb", "glazewm", "explorer", "ShellExperienceHost", "SearchHost", "StartMenuExperienceHost", "TextInputHost", "RyokuSettings" };
            return list.Where(w => w.Process.Length > 0 && !skip.Contains(w.Process))
                       .GroupBy(w => w.Process, StringComparer.OrdinalIgnoreCase).Select(g => g.First())
                       .OrderBy(w => w.Process, StringComparer.OrdinalIgnoreCase).ToList();
        }

        /// the overview's machine dossier
        public static List<KeyValuePair<string, string>> Dossier()
        {
            var d = new List<KeyValuePair<string, string>>();
            void Add(string k, string v) { if (!string.IsNullOrWhiteSpace(v)) d.Add(new KeyValuePair<string, string>(k, v)); }
            try
            {
                Add("Компьютер", $"{Environment.UserName} @ {Environment.MachineName}");
                using (var s = new ManagementObjectSearcher("SELECT Caption, BuildNumber, LastBootUpTime, TotalVisibleMemorySize FROM Win32_OperatingSystem"))
                    foreach (ManagementObject os in s.Get())
                    {
                        Add("Windows", $"{V.Str(os["Caption"]).Replace("Microsoft ", "")} · сборка {os["BuildNumber"]}");
                        var mem = Convert.ToDouble(os["TotalVisibleMemorySize"]) / 1024 / 1024;
                        var cpu = Wmi("SELECT Name FROM Win32_Processor", "Name").FirstOrDefault();
                        Add("Процессор", System.Text.RegularExpressions.Regex.Replace(cpu ?? "", @"\s+", " ").Trim());
                        var gpu = Wmi("SELECT Name FROM Win32_VideoController", "Name").FirstOrDefault(n => !System.Text.RegularExpressions.Regex.IsMatch(n, "Basic|Remote|Virtual|Parsec"));
                        Add("Видеокарта", gpu);
                        Add("Память", $"{mem:N0} ГБ");
                        var up = DateTime.Now - ManagementDateTimeConverter.ToDateTime(V.Str(os["LastBootUpTime"]));
                        Add("Работает", $"{up.Days} д {up.Hours} ч {up.Minutes} мин");
                    }
            }
            catch { }
            return d;
        }

        static IEnumerable<string> Wmi(string q, string prop)
        {
            var r = new List<string>();
            try { using (var s = new ManagementObjectSearcher(q)) foreach (ManagementObject o in s.Get()) r.Add(V.Str(o[prop])); } catch { }
            return r;
        }
    }
}
