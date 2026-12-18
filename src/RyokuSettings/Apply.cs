using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Windows.Threading;
using Microsoft.Win32;

namespace Ryoku.Settings
{
    partial class MainWindow
    {
        const string PersonalizeKey = @"HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize";
        const string TaskbarKey = @"HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\StuckRects3";
        const string ConsoleKey = @"HKCU\Console\%%Startup";
        const string WtConsole = "{2EACA947-7F5F-4CFA-BA87-8F7FBEEFBE69}";
        const string WtTerminal = "{E12CFF52-A866-4C77-9A90-F570A7AA2C6B}";
        const string LetWindowsDecide = "{00000000-0000-0000-0000-000000000000}";
        static string GlazeLnk => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Startup), "GlazeWM.lnk");

        Process Job;
        bool JobProgress;
        string LastProgress;
        List<string> PendingAtSave = new List<string>();
        DispatcherTimer JobTimer;

        static IEnumerable<string> ProfilePaths()
        {
            var docs = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments);
            yield return Path.Combine(docs, @"WindowsPowerShell\Microsoft.PowerShell_profile.ps1");
            yield return Path.Combine(docs, @"PowerShell\Microsoft.PowerShell_profile.ps1");
        }
        /// lib\profile.ps1 Test-RyokuGreeting: the profiles run fastfetch
        static bool GreetingOn() => ProfilePaths().Any(p => { try { return File.Exists(p) && File.ReadAllText(p).Contains("{ fastfetch }"); } catch { return false; } });

        /// the first ReadState runs on a worker thread while WPF loads (started in Main)
        static System.Threading.Tasks.Task<(Bag, List<StartupItem>, ZapretInfo)> _preload;
        public static void Preload() => _preload = System.Threading.Tasks.Task.Run(() => ReadStateCore());

        /// everything the window edits, as one flat map
        Bag ReadState()
        {
            (Bag st, List<StartupItem> items, ZapretInfo z) r;
            var pre = _preload; _preload = null;
            try { r = pre != null ? pre.Result : ReadStateCore(); } catch { r = ReadStateCore(); }
            StartupItems = r.items; Zapret = r.z;
            return r.st;
        }

        static (Bag, List<StartupItem>, ZapretInfo) ReadStateCore()
        {
            var st = Store.Load();
            var cfg = Json.ReadFile(R.P("ryomat.json"));
            st["ryomat.type"] = Json.Str(cfg, "type");
            st["ryomat.mode"] = Json.Str(cfg, "mode");
            st["ryomat.accent"] = V.Bool(Json.Get(cfg, "system", "accent"));
            st["ryomat.titleBars"] = V.Bool(Json.Get(cfg, "system", "accentOnTitleBars"));
            st["ryomat.cmdpal"] = Json.Str(cfg, "system", "cmdpal");
            st["win.dark"] = V.Int(Reg.Get(PersonalizeKey, "AppsUseLightTheme"), 1) == 0 && V.Int(Reg.Get(PersonalizeKey, "SystemUsesLightTheme"), 1) == 0;
            st["win.transparency"] = V.Int(Reg.Get(PersonalizeKey, "EnableTransparency"), 1) != 0;
            var tb = Reg.Get(TaskbarKey, "Settings") as byte[];
            st["win.taskbar"] = tb != null && tb.Length > 8 && (tb[8] & 1) != 0;
            st["win.console"] = V.Str(Reg.Get(ConsoleKey, "DelegationTerminal")) == WtTerminal;
            st["auto.glazewm"] = File.Exists(GlazeLnk);
            st["auto.wallpaper"] = Tasks.Exists("Ryoku Wallpaper");
            st["auto.gamemode"] = Tasks.Exists("Ryoku Game Mode");
            st["shell.greeting"] = GreetingOn();
            // programs at logon: one switch per row, start.<id> (terminal, steam, run:<name>, lnk:<file>)
            List<StartupItem> items;
            try { items = Startup.Items(); } catch { items = new List<StartupItem>(); }
            foreach (var i in items) st["start." + i.Id] = i.Enabled;
            var z = ZapretInfo.Read();
            st["zapret.strategy"] = z.Current;
            st["zapret.autoUpdate"] = z.AutoUpdate;
            st["zapret.autoStrategy"] = z.AutoStrategy;
            var gt = R.P("games.txt");
            st["games.text"] = File.Exists(gt) ? File.ReadAllText(gt, Encoding.UTF8).TrimEnd() : "";
            return (st, items, z);
        }

        void SetupTimers()
        {
            JobTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(250) };
            JobTimer.Tick += (s, e) =>
            {
                if (Job != null && !Job.HasExited && JobProgress)   // zapret.ps1: "5/23 · general (ALT4)"
                {
                    var pr = Json.Str(Json.ReadFile(R.C("zapret", "state.json")), "progress");
                    if (pr.Length > 0 && pr != LastProgress) { LastProgress = pr; SetStatus($"Применяю · {BusyWhat} · {pr}", "Sun"); }
                }
                if (Job == null || !Job.HasExited) return;
                JobTimer.Stop();
                JobProgress = false; LastProgress = null;
                var code = Job.ExitCode;
                Job.Dispose(); Job = null;
                LastError = code != 0 ? "Ошибка при применении · см. " + R.C("settings-apply.log") : null;
                CompleteApply();
            };
        }

        /// runs PowerShell lines in a hidden Windows PowerShell 5.1 (ryomat needs it), logs to <state>\settings-apply.log
        void StartBackground(IEnumerable<string> lines, string what)
        {
            if (Job != null) { SetStatus("Подожди, ещё применяю", "Sun"); return; }
            var ps1 = R.C("settings-apply.ps1");
            var log = R.C("settings-apply.log");
            var body = new List<string>
            {
                "$ErrorActionPreference = 'Continue'",
                $"Start-Transcript -Path {Sys.Q(log)} -Force | Out-Null",
                $"Set-Location -LiteralPath {Sys.Q(R.Root)}",
                "$failed = $false",
                "trap { Write-Host \"ERROR: $_\"; $failed = $true; continue }",
            };
            body.AddRange(lines);
            body.Add("Stop-Transcript | Out-Null");
            body.Add("if ($failed) { exit 1 } else { exit 0 }");
            File.WriteAllText(ps1, string.Join("\r\n", body), Json.Utf8Bom);
            Job = Process.Start(new ProcessStartInfo(Sys.PowerShell, $"-NoProfile -ExecutionPolicy Bypass -File \"{ps1}\"") { UseShellExecute = false, CreateNoWindow = true });
            SetBusy(true, what);
            JobTimer.Start();
        }

        void StartElevated(string file, string args, string done)
        {
            try
            {
                var psi = file.EndsWith(".ps1", StringComparison.OrdinalIgnoreCase)
                    ? new ProcessStartInfo(Sys.PowerShell, $"-NoProfile -ExecutionPolicy Bypass -File \"{file}\" {args}".Trim())
                    : new ProcessStartInfo(file, args) { WindowStyle = ProcessWindowStyle.Hidden };
                psi.UseShellExecute = true; psi.Verb = "runas";
                Process.Start(psi);
                SetStatus(done, "Ink");
                var t = new DispatcherTimer { Interval = TimeSpan.FromSeconds(2) };
                t.Tick += (s, e) => { t.Stop(); Zapret = ZapretInfo.Read(); if (Job == null) Refresh(); };
                t.Start();
            }
            catch { SetStatus("Права администратора не выданы", "Alert"); }
        }

        void CompleteApply()
        {
            UpdatePalette();
            var keep = Pending().ToDictionary(k => k, k => Draft[k]);   // edits made while applying survive
            Committed = ReadState();
            Draft = Committed.Clone();
            foreach (var kv in keep) if (!PendingAtSave.Contains(kv.Key)) Draft[kv.Key] = kv.Value;
            Busy = false;
            SetBusy(false, "");
            if (RescanAfter) { RescanAfter = false; Installed = null; StartWingetScan(); }
            Refresh(false);
        }

        void SaveDraft(bool zapretInstall = false)
        {
            if (Busy) return;
            var pending = Pending();
            if (pending.Count == 0 && !zapretInstall) return;
            PendingAtSave = pending;
            var lines = new List<string>();
            bool render = false, regen = false;

            // settings.json
            var setKeys = pending.Where(k => Defaults.Contains(k) && !System.Text.RegularExpressions.Regex.IsMatch(k, @"^(ryomat|win|auto|zapret|games|start|agent)\.") && k != "shell.greeting").ToList();
            var flat = Store.Load();
            foreach (var k in pending) if (flat.Contains(k)) flat[k] = Draft[k];
            if (pending.Count > 0) Store.Save(flat);
            if (setKeys.Count > 0) render = true;
            if (pending.Contains("shell.greeting"))
                lines.Add($". {Sys.Q(R.P("lib", "profile.ps1"))}; Set-RyokuProfile ${(V.Bool(Draft["shell.greeting"]) ? "true" : "false")} | Out-Null");

            // ryomat.json
            var rk = pending.Where(k => k.StartsWith("ryomat.")).ToList();
            if (rk.Count > 0)
            {
                var path = R.P("ryomat.json");
                var cfg = Json.ReadFile(path) as Dictionary<string, object> ?? new Dictionary<string, object>();
                cfg["type"] = V.Str(Draft["ryomat.type"]); cfg["mode"] = V.Str(Draft["ryomat.mode"]);
                if (!(cfg.TryGetValue("system", out var so) && so is Dictionary<string, object> sys)) { sys = new Dictionary<string, object>(); cfg["system"] = sys; }
                sys["accent"] = V.Bool(Draft["ryomat.accent"]);
                sys["accentOnTitleBars"] = V.Bool(Draft["ryomat.titleBars"]);
                sys["cmdpal"] = V.Str(Draft["ryomat.cmdpal"]);
                Json.WriteFile(path, cfg);
                if (rk.Contains("ryomat.type") || rk.Contains("ryomat.mode")) regen = true; else render = true;
                if (rk.Contains("ryomat.accent") && !V.Bool(Draft["ryomat.accent"])) lines.Add($"& {Sys.Q(R.P("ryomat.ps1"))} restore-system");
            }

            // games.txt
            if (pending.Contains("games.text"))
            {
                File.WriteAllText(R.P("games.txt"), V.Str(Draft["games.text"]).TrimEnd() + "\r\n", Json.Utf8NoBom);
                render = true;
            }

            // Windows (registry, instant)
            bool winChanged = false;
            if (pending.Contains("win.dark"))
            {
                var v = V.Bool(Draft["win.dark"]) ? 0 : 1;
                Reg.Set(PersonalizeKey, "AppsUseLightTheme", v, RegistryValueKind.DWord);
                Reg.Set(PersonalizeKey, "SystemUsesLightTheme", v, RegistryValueKind.DWord);
                winChanged = true;
            }
            if (pending.Contains("win.transparency"))
            {
                Reg.Set(PersonalizeKey, "EnableTransparency", V.Bool(Draft["win.transparency"]) ? 1 : 0, RegistryValueKind.DWord);
                winChanged = true;
            }
            if (pending.Contains("win.console"))
            {
                var on = V.Bool(Draft["win.console"]);
                Reg.Set(ConsoleKey, "DelegationConsole", on ? WtConsole : LetWindowsDecide, RegistryValueKind.String);
                Reg.Set(ConsoleKey, "DelegationTerminal", on ? WtTerminal : LetWindowsDecide, RegistryValueKind.String);
            }
            if (winChanged) Native.SettingChange("ImmersiveColorSet");
            if (pending.Contains("win.taskbar"))
            {
                if (Reg.Get(TaskbarKey, "Settings") is byte[] s && s.Length > 8)
                {
                    s[8] = V.Bool(Draft["win.taskbar"]) ? (byte)(s[8] | 1) : (byte)(s[8] & 0xFE);
                    Reg.Set(TaskbarKey, "Settings", s, RegistryValueKind.Binary);
                    lines.Add("Get-Process explorer -ErrorAction SilentlyContinue | Stop-Process -Force");
                }
            }

            // autostart
            if (pending.Contains("auto.glazewm"))
            {
                if (V.Bool(Draft["auto.glazewm"])) Sys.MakeShortcut(GlazeLnk, Machine.GlazeExe, "start", Path.GetDirectoryName(Machine.GlazeExe), null, "Ryoku: GlazeWM (starts YASB)");
                else { try { File.Delete(GlazeLnk); } catch { } }
            }
            if (pending.Contains("auto.wallpaper"))
                lines.Add($"& {Sys.Q(R.P("wallpaper-engine.ps1"))} {(V.Bool(Draft["auto.wallpaper"]) ? "-Autostart" : "-RemoveAutostart")}");
            if (pending.Contains("auto.gamemode"))
                lines.Add($"& {Sys.Q(R.M("game-mode", "game-mode.ps1"))} {(V.Bool(Draft["auto.gamemode"]) ? "-Autostart" : "-RemoveAutostart")}");
            // Ryoku Agent re-reads settings.json by itself; just make sure it runs when one of its features is on
            if (pending.Any(k => k.StartsWith("agent.")) && (V.Bool(Draft["agent.doubleSpace"]) || V.Bool(Draft["agent.quietTaskbar"])) && !Sys.ProcessRunning("RyokuAgent"))
                lines.Add($". {Sys.Q(R.P("lib", "autostart.ps1"))}; Start-RyokuAgent");
            // programs at logon (HKCU, instant)
            string startupErr = null;
            foreach (var k in pending.Where(x => x.StartsWith("start.")))
            {
                try { Startup.Set(k.Substring(6), V.Bool(Draft[k])); }
                catch (Exception ex) { startupErr = "Ошибка · автозапуск: " + ex.Message; lines.Add($"Write-Host {Sys.Q("ERROR: " + startupErr)}; $failed = $true"); }
            }

            // palette / templates
            var ryomat = Sys.Q(R.P("ryomat.ps1"));
            if (regen)
            {
                var s = Scheme();
                var img = Json.Str(s, "image");
                if (s != null && Json.Str(s, "type") == "signature" && V.Str(Draft["ryomat.type"]) == "ryoku") lines.Add($"& {ryomat} signature");
                else if (img.Length > 0 && File.Exists(img)) lines.Add($"& {ryomat} image {Sys.Q(img)}");
                else if (Json.Str(s, "source_color").Length > 0) lines.Add($"& {ryomat} color {Sys.Q(Json.Str(s, "source_color"))}");
                else lines.Add($"& {ryomat} signature");
            }
            else if (render) lines.Add($"& {ryomat} apply");

            // zapret: the admin part of install.ps1 (one UAC prompt), the same code the installer uses
            if (pending.Contains("zapret.strategy") || zapretInstall)
            {
                var strategy = V.Str(Draft["zapret.strategy"]);
                if (strategy.Length == 0) strategy = "general";
                var job = R.C("settings-admin.json");
                Json.WriteFile(job, new Dictionary<string, object> { ["Packages"] = new object[0], ["Zapret"] = new Dictionary<string, object> { ["Dir"] = Zapret.Dir, ["Strategy"] = strategy } });
                lines.Add($"try {{ Start-Process powershell.exe -Verb RunAs -Wait -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File','\"{R.P("install.ps1")}\"','-AdminPhase','\"{job}\"' }} catch {{ Write-Host 'ERROR: admin rights not granted'; $failed = $true }}");
                lines.Add($"if (Test-Path -LiteralPath {Sys.Q(job + ".result")}) {{ $r = Get-Content -LiteralPath {Sys.Q(job + ".result")} -Raw | ConvertFrom-Json; foreach ($f in @($r.Failed)) {{ if ($f) {{ Write-Host \"ERROR: $f\"; $failed = $true }} }} }}");
            }
            // zapret automation: the "Ryoku zapret" task (SYSTEM), zapret.ps1 asks UAC for it
            if (pending.Contains("zapret.autoUpdate") || pending.Contains("zapret.autoStrategy"))
            {
                var flags = (V.Bool(Draft["zapret.autoUpdate"]) ? " -Update" : "") + (V.Bool(Draft["zapret.autoStrategy"]) ? " -Strategy" : "");
                lines.Add($"& {Sys.Q(R.M("zapret", "zapret.ps1"))} schedule{flags} -Dir {Sys.Q(Zapret.Dir)}");
                lines.Add("if ($LASTEXITCODE) { $failed = $true }");
            }

            if (lines.Count > 0) StartBackground(lines, $"{pending.Count} {Sys.Plural(pending.Count, "изменение", "изменения", "изменений")}");
            else { LastError = startupErr; CompleteApply(); }
        }
    }
}
