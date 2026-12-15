using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using Microsoft.Win32;

namespace Ryoku.Settings
{
    /// Programs at logon (Autostart page). Everything per user, no admin rights:
    ///   HKCU\...\Run                       the command lines (apps write their own here too: Steam, Discord, RiotClient)
    ///   HKCU\...\Explorer\StartupApproved  the on/off flag Task Manager's "Startup apps" uses
    ///   the Startup folder                 shortcuts (GlazeWM lives there, its own switch is auto.glazewm)
    /// Turning an app's own entry off only flips the StartupApproved flag, so turning it on again restores it exactly.
    /// Entries Ryoku created ("Ryoku: ...") are deleted instead.
    sealed class StartupItem
    {
        public string Id, Name, Desc, RunName, Command;
        public bool Known, Ryoku, Enabled;
    }

    static class Startup
    {
        const string RunKey = @"HKCU\Software\Microsoft\Windows\CurrentVersion\Run";
        const string ApprovedRun = @"HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run";
        const string ApprovedLnk = @"HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder";
        public const string Prefix = "Ryoku: ";

        public static string Folder => Environment.GetFolderPath(Environment.SpecialFolder.Startup);

        sealed class App { public string Id, Name, Desc, Exe, Args = "", RunName; public Func<string, string, bool> Match; }

        static string First(params string[] candidates)
        {
            foreach (var c in candidates)
            {
                if (string.IsNullOrEmpty(c)) continue;
                if (c.Contains("\\")) { if (File.Exists(c)) return c; }
                else { var w = Sys.Which(c); if (w != null) return w; }
            }
            return null;
        }

        /// the apps Ryoku knows how to start well; only the installed ones are listed
        static List<App> Catalog()
        {
            var la = Sys.Env("LOCALAPPDATA"); var pf = Sys.Env("ProgramFiles"); var pf86 = Sys.Env("ProgramFiles(x86)"); var win = Sys.Env("WINDIR");
            var wt = First("wt.exe");
            var pwsh = First(@"C:\Program Files\PowerShell\7\pwsh.exe", "pwsh.exe");
            var list = new List<App>
            {
                new App { Id = "terminal", Name = "Windows Terminal", Desc = "Откроется окно терминала с профилем по умолчанию.", Exe = wt,
                          Match = (leaf, cmd) => (leaf == "wt.exe" && !Regex.IsMatch(cmd, @"\s-p\s")) || leaf == "windowsterminal.exe" },
                new App { Id = "pwsh", Name = "PowerShell 7", Desc = "Окно PowerShell 7 (вкладкой Windows Terminal, если он стоит).",
                          Exe = wt != null && pwsh != null ? wt : pwsh, Args = wt != null && pwsh != null ? "-p \"PowerShell\"" : "",
                          Match = (leaf, cmd) => leaf == "pwsh.exe" || (leaf == "wt.exe" && Regex.IsMatch(cmd, @"-p\s+""?PowerShell""?(\s|$)")) },
                new App { Id = "winps", Name = "Windows PowerShell", Desc = "Встроенный PowerShell 5.1 (вкладкой Windows Terminal, если он стоит).",
                          Exe = wt ?? First(Path.Combine(win, @"System32\WindowsPowerShell\v1.0\powershell.exe")), Args = wt != null ? "-p \"Windows PowerShell\"" : "",
                          Match = (leaf, cmd) => (leaf == "powershell.exe" && !Regex.IsMatch(cmd, @"\s-(f|file|c|command|enc)\b", RegexOptions.IgnoreCase)) || (leaf == "wt.exe" && cmd.Contains("-p \"Windows PowerShell\"")) },
                new App { Id = "hiddify", Name = "Hiddify", Desc = "VPN-клиент. Подключение - как настроено в самом Hiddify.",
                          Exe = First(Path.Combine(pf, @"Hiddify\Hiddify.exe"), Path.Combine(la, @"Programs\Hiddify\Hiddify.exe")), Match = (leaf, cmd) => leaf == "hiddify.exe" },
                new App { Id = "discord", Name = "Discord", Desc = "Свёрнутым в трей.", RunName = "Discord",
                          Exe = First(Path.Combine(la, @"Discord\Update.exe")), Args = "--processStart Discord.exe --process-start-args \"--start-minimized\"",
                          Match = (leaf, cmd) => leaf == "discord.exe" || (leaf == "update.exe" && cmd.Contains("Discord")) },
                new App { Id = "ayugram", Name = "AyuGram", Desc = "Свёрнутым в трей.", Exe = First("AyuGram.exe"), Args = "-autostart", Match = (leaf, cmd) => leaf == "ayugram.exe" },
                new App { Id = "steam", Name = "Steam", Desc = "Тихо, без окна.", RunName = "Steam", Exe = First(Path.Combine(pf86, @"Steam\steam.exe")), Args = "-silent", Match = (leaf, cmd) => leaf == "steam.exe" },
                new App { Id = "riot", Name = "Riot Client", Desc = "В фоне: обновления LoL и Vanguard заранее.", RunName = "RiotClient",
                          Exe = First(@"C:\Riot Games\Riot Client\RiotClientServices.exe"), Args = "--launch-background-mode", Match = (leaf, cmd) => leaf == "riotclientservices.exe" },
                new App { Id = "chrome", Name = "Google Chrome", Desc = "Откроется окно браузера.",
                          Exe = First(Path.Combine(pf, @"Google\Chrome\Application\chrome.exe"), Path.Combine(la, @"Google\Chrome\Application\chrome.exe")), Match = (leaf, cmd) => leaf == "chrome.exe" },
            };
            return list.Where(a => a.Exe != null).ToList();
        }

        /// "C:\a b\x.exe" -args  /  C:\a\x.exe -args  ->  x.exe (lower case)
        static string ExeLeaf(string cmd)
        {
            var c = Environment.ExpandEnvironmentVariables(cmd.Trim());
            string p;
            var m = Regex.Match(c, "^\"([^\"]+)\"");
            if (m.Success) p = m.Groups[1].Value;
            else { m = Regex.Match(c, @"^(.+?\.(exe|cmd|bat|lnk))(\s|$)", RegexOptions.IgnoreCase); p = m.Success ? m.Groups[1].Value : c.Split(' ')[0]; }
            try { return Path.GetFileName(p).ToLowerInvariant(); } catch { return ""; }
        }

        static bool Approved(string key, string name)
        {
            var b = Reg.Get(key, name) as byte[];
            if (b == null || b.Length < 1) return true;   // no flag = enabled
            return (b[0] & 1) == 0;                        // 02/06 enabled, 03/07 disabled
        }
        static void SetApproved(string key, string name, bool on)
        {
            var b = new byte[12];
            if (on) b[0] = 2; else { b[0] = 3; BitConverter.GetBytes(DateTime.UtcNow.ToFileTimeUtc()).CopyTo(b, 4); }
            Reg.Set(key, name, b, RegistryValueKind.Binary);
        }

        public static List<StartupItem> Items()
        {
            var run = new Dictionary<string, string>();
            foreach (var n in Reg.ValueNames(RunKey)) if (n.Length > 0) run[n] = V.Str(Reg.Get(RunKey, n));
            var claimed = new HashSet<string>();
            var items = new List<StartupItem>();
            foreach (var a in Catalog())
            {
                string hit = null;
                foreach (var n in run.Keys.OrderBy(x => x, StringComparer.OrdinalIgnoreCase))
                {
                    if (claimed.Contains(n)) continue;
                    if (n == a.RunName || a.Match(ExeLeaf(run[n]), run[n])) { hit = n; break; }
                }
                if (hit != null) claimed.Add(hit);
                items.Add(new StartupItem
                {
                    Id = a.Id, Name = a.Name, Desc = a.Desc, Known = true, Ryoku = hit != null && hit.StartsWith(Prefix),
                    RunName = hit, Command = hit != null ? run[hit] : "", Enabled = hit != null && Approved(ApprovedRun, hit)
                });
            }
            foreach (var n in run.Keys.OrderBy(x => x, StringComparer.OrdinalIgnoreCase))
            {
                if (claimed.Contains(n)) continue;
                var isR = n.StartsWith(Prefix);
                items.Add(new StartupItem
                {
                    Id = "run:" + n, Name = isR ? n.Substring(Prefix.Length) : n, Desc = run[n], Ryoku = isR,
                    RunName = n, Command = run[n], Enabled = Approved(ApprovedRun, n)
                });
            }
            try
            {
                foreach (var f in new DirectoryInfo(Folder).GetFiles())
                {
                    if (f.Name.Equals("desktop.ini", StringComparison.OrdinalIgnoreCase) || f.Name.Equals("GlazeWM.lnk", StringComparison.OrdinalIgnoreCase)) continue;
                    items.Add(new StartupItem
                    {
                        Id = "lnk:" + f.Name, Name = Path.GetFileNameWithoutExtension(f.Name), Desc = "Папка «Автозагрузка» · " + f.Name,
                        Command = f.FullName, Enabled = Approved(ApprovedLnk, f.Name)
                    });
                }
            }
            catch { }
            return items;
        }

        public static void Set(string id, bool on)
        {
            if (id.StartsWith("lnk:")) { SetApproved(ApprovedLnk, id.Substring(4), on); return; }
            var item = Items().FirstOrDefault(i => i.Id == id);
            if (item?.RunName != null)
            {
                if (!on && item.Ryoku && item.Known) { Reg.Delete(RunKey, item.RunName); Reg.Delete(ApprovedRun, item.RunName); }   // ours: delete
                else SetApproved(ApprovedRun, item.RunName, on);
                return;
            }
            if (!on) return;
            var a = Catalog().FirstOrDefault(x => x.Id == id) ?? throw new InvalidOperationException("неизвестная запись автозапуска: " + id);
            var name = a.RunName ?? Prefix + a.Name;
            Reg.Set(RunKey, name, ("\"" + a.Exe + "\" " + a.Args).Trim(), RegistryValueKind.String);
            SetApproved(ApprovedRun, name, true);
        }

        /// any program, script or shortcut picked by hand -> "Ryoku: <name>" in Run; returns the item id
        public static string Add(string path)
        {
            string cmd;
            switch (Path.GetExtension(path).ToLowerInvariant())
            {
                case ".ps1": cmd = $"powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"{path}\""; break;
                case ".lnk":
                    var sc = Sys.ReadShortcut(path);
                    cmd = sc.Target.Length > 0 ? $"\"{sc.Target}\" {sc.Args}" : $"explorer.exe \"{path}\"";
                    break;
                default: cmd = $"\"{path}\""; break;
            }
            var bas = Prefix + Path.GetFileNameWithoutExtension(path);
            var name = bas; var names = Reg.ValueNames(RunKey);
            for (int i = 2; names.Contains(name); i++) name = $"{bas} ({i})";
            Reg.Set(RunKey, name, cmd.Trim(), RegistryValueKind.String);
            SetApproved(ApprovedRun, name, true);
            return "run:" + name;
        }

        /// only entries added in Ryoku Settings can be removed (an app's own entry is just switched off)
        public static void Remove(string id)
        {
            if (!id.StartsWith("run:" + Prefix)) throw new InvalidOperationException("убрать можно только записи, добавленные здесь");
            var n = id.Substring(4);
            Reg.Delete(RunKey, n); Reg.Delete(ApprovedRun, n);
        }
    }
}
