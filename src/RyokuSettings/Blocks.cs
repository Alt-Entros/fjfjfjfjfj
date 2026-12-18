using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;

namespace Ryoku.Settings
{
    partial class MainWindow
    {
        // =============================================================== colors
        /// "preview.gif" from Wallpaper Engine says nothing - use the title from its project.json
        static string SourceName(object s)
        {
            if (s == null) return "нет схемы";
            if (Json.Str(s, "type") == "signature") return "Фирменная Ryoku";
            var img = Json.Str(s, "image");
            if (img.Length == 0) return "Цвет " + Json.Str(s, "source_color");
            try
            {
                var proj = Path.Combine(Path.GetDirectoryName(img), "project.json");
                if (Path.GetFileNameWithoutExtension(img) == "preview" && File.Exists(proj)) { var t = Json.Str(Json.ReadFile(proj), "title"); if (t.Length > 0) return t; }
                return Path.GetFileNameWithoutExtension(img);
            }
            catch { return img; }
        }

        UIElement BuildSource()
        {
            var s = Scheme();
            var g = NewGrid("Auto", "*"); g.Margin = T(18, 16, 18, 16);
            var thumb = s != null ? Thumb(Json.Str(s, "image"), 220) : null;
            if (thumb != null) { thumb.Margin = T(0, 0, 20, 0); Add(g, thumb, 0); }
            var sp = new StackPanel();
            sp.Children.Add(Label("Сейчас", "InkFaint", 9.5));
            var w = Text(SourceName(s), "FUi", 15, "Ink", "Medium"); w.Margin = T(0, 4, 0, 0); sp.Children.Add(w);
            if (s != null) { var m = Text($"{Json.Str(s, "type")} · {Json.Str(s, "mode")} · источник {Json.Str(s, "source_color")}", "FMono", 11, "InkFaint"); m.Margin = T(0, 4, 0, 14); sp.Children.Add(m); }
            var btns = new WrapPanel();
            void B(Button b) { b.Margin = T(0, 0, 8, 8); btns.Children.Add(b); }
            B(NewButton("Из текущих обоев", () => StartBackground(new[] { $"& {Sys.Q(R.P("wallpaper-engine.ps1"))} -Force" }, "палитра из обоев"), tip: "Обои Wallpaper Engine, если он запущен, иначе обои Windows"));
            B(NewButton("Картинка…", SelectPaletteImage));
            B(NewButton("Фирменная", () => StartBackground(new[] { $"& {Sys.Q(R.P("ryomat.ps1"))} signature" }, "фирменная палитра"), tip: "Чёрная бумага, кость, красное солнце"));
            sp.Children.Add(btns);
            // one colour
            var cg = NewGrid("Auto", "120", "Auto"); cg.Margin = T(0, 6, 0, 0);
            var cl = Text("Из цвета", "FUi", 13, "InkDim", noWrap: true); cl.VerticalAlignment = VerticalAlignment.Center; cl.Margin = T(0, 0, 10, 0);
            Add(cg, cl, 0);
            var tb = new TextBox { Style = St("RyoText"), Text = s != null ? Json.Str(s, "source_color") : "#e2342a" };
            Res(tb, Control.FontFamilyProperty, "FMono");
            Add(cg, tb, 1);
            Add(cg, NewButton("Применить", () =>
            {
                var hex = tb.Text.Trim();
                if (!Regex.IsMatch(hex, "^#?[0-9a-fA-F]{6}$")) { SetStatus("Цвет в формате #rrggbb", "Alert"); return; }
                hex = "#" + hex.TrimStart('#');
                StartBackground(new[] { $"& {Sys.Q(R.P("ryomat.ps1"))} color {Sys.Q(hex)}" }, "палитра из " + hex);
            }), 2);
            sp.Children.Add(cg);
            Add(g, sp, 1);
            return g;
        }
        void SelectPaletteImage()
        {
            var dlg = new Microsoft.Win32.OpenFileDialog
            {
                Title = "Картинка для палитры (станет обоями)", Filter = "Картинки|*.jpg;*.jpeg;*.png;*.bmp;*.gif|Все файлы|*.*",
                InitialDirectory = Environment.GetFolderPath(Environment.SpecialFolder.MyPictures)
            };
            if (dlg.ShowDialog(this) == true)
                StartBackground(new[] { $"& {Sys.Q(R.P("ryomat.ps1"))} image {Sys.Q(dlg.FileName)} -SetWallpaper" }, "палитра из " + Path.GetFileName(dlg.FileName));
        }

        UIElement BuildSwatches()
        {
            var s = Scheme();
            var sp = new StackPanel { Margin = T(18, 16, 18, 6) };
            if (s == null) { sp.Children.Add(Text("Схемы ещё нет - выбери источник выше.", "FUi", 13, "InkFaint")); return sp; }
            var colors = Json.Get(s, "colors");
            sp.Children.Add(Swatches(new[] { "paper", "paper_lift", "keycap", "ink", "ink_dim", "ink_muted", "ink_faint", "sun", "primary", "secondary", "tertiary", "outline" }, colors, 40));
            var lab = Label("ANSI 16", "InkFaint", 9.5); lab.Margin = T(0, 6, 0, 10);
            sp.Children.Add(lab);
            sp.Children.Add(Swatches(new[] { "term_black", "term_red", "term_green", "term_yellow", "term_blue", "term_magenta", "term_cyan", "term_white",
                "term_bright_black", "term_bright_red", "term_bright_green", "term_bright_yellow", "term_bright_blue", "term_bright_magenta", "term_bright_cyan", "term_bright_white" }, colors, 26));
            return sp;
        }

        // ============================================================= monitors
        bool BarOn(string dev)
        {
            var cur = V.Str(Draft["bar.screens"]);
            if (cur.Length == 0 || cur == "*") return true;
            return cur.Split(',').Select(x => x.Trim()).Contains(dev);
        }
        void SetBarScreen(string dev, bool on)
        {
            if (Syncing) return;
            var all = Monitors.Select(m => m.Device).Where(d => d.Length > 0).ToList();
            var cur = V.Str(Draft["bar.screens"]);
            var set = cur.Length == 0 || cur == "*" ? all.ToList() : cur.Split(',').Select(x => x.Trim()).Where(x => x.Length > 0).ToList();
            if (on) { if (!set.Contains(dev)) set.Add(dev); } else set.Remove(dev);
            if (set.Count == 0) { SetStatus("Бар должен остаться хотя бы на одном экране", "Alert"); Refresh(); return; }
            SetDraft("bar.screens", all.All(set.Contains) ? "*" : string.Join(",", set));
        }
        UIElement BuildScreens()
        {
            var rows = new List<UIElement>();
            foreach (var m in Monitors)
            {
                var g = NewGrid("Auto", "*", "Auto"); g.Margin = T(18, 14, 18, 14);
                var num = Text((m.Index + 1).ToString(), "FDisplay", 30, "Ink", noWrap: true); num.Margin = T(0, 0, 18, 0); num.VerticalAlignment = VerticalAlignment.Center;
                Add(g, num, 0);
                var info = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
                info.Children.Add(Text(m.Name, "FUi", 15, "Ink", "Medium", true));
                var ws = string.Join(" ", m.Workspaces.Select(x => int.TryParse(x, out var n) && n >= 1 && n <= 9 ? WsKanji[n - 1].ToString() : x));
                var bits = new List<string> { $"{m.W}×{m.H}", m.Device };
                if (m.Primary) bits.Add("основной");
                if (ws.Length > 0) bits.Add("сейчас " + ws);
                var sub = Text(string.Join(" · ", bits), "FMono", 11, "InkFaint", noWrap: true); sub.Margin = T(0, 3, 0, 0);
                info.Children.Add(sub);
                Add(g, info, 1);
                var right = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                var lab = Label("Бар", "InkDim", 10.5); lab.VerticalAlignment = VerticalAlignment.Center; lab.Margin = T(0, 0, 12, 0);
                right.Children.Add(lab);
                var t = new ToggleButton { Style = St("RyoSwitch"), IsChecked = BarOn(m.Device), IsEnabled = m.Device.Length > 0 };
                var dev = m.Device;
                t.Checked += (s, e) => SetBarScreen(dev, true);
                t.Unchecked += (s, e) => SetBarScreen(dev, false);
                right.Children.Add(t);
                Add(g, right, 2);
                rows.Add(g);
            }
            if (rows.Count == 0) rows.Add(Text("Мониторы не найдены.", "FUi", 13, "InkFaint"));
            return Rows(rows);
        }

        // ========================================================= window rules
        List<string> RuleNames(string key) => Regex.Split(V.Str(Draft[key]), "\r?\n")
            .Select(l => Regex.Replace(Regex.Replace(l, "#.*$", "").Trim(), @"\.exe$", "", RegexOptions.IgnoreCase)).Where(x => x.Length > 0).ToList();
        void AddRuleProcess(string key, string proc)
        {
            var other = key == "rules.float" ? "rules.ignore" : "rules.float";
            if (!RuleNames(key).Contains(proc)) { var txt = V.Str(Draft[key]).TrimEnd(); Draft[key] = txt.Length > 0 ? txt + "\r\n" + proc : proc; }
            if (RuleNames(other).Contains(proc))
                Draft[other] = string.Join("\r\n", Regex.Split(V.Str(Draft[other]), "\r?\n").Where(l => Regex.Replace(Regex.Replace(l, "#.*$", "").Trim(), @"\.exe$", "", RegexOptions.IgnoreCase) != proc));
            KeepScroll = true;
            ShowPage("rules");
        }
        UIElement BuildOpenWindows()
        {
            var fl = RuleNames("rules.float"); var ig = RuleNames("rules.ignore");
            var rows = new List<UIElement>();
            foreach (var w in Machine.OpenWindows())
            {
                var g = NewGrid("*", "Auto", "Auto"); g.Margin = T(18, 10, 18, 10);
                var info = new StackPanel();
                info.Children.Add(Text(w.Process, "FMono", 12.5, "Ink", noWrap: true));
                var tt = Text(w.Title, "FUi", 12, "InkFaint", noWrap: true); tt.TextTrimming = TextTrimming.CharacterEllipsis; tt.Margin = T(0, 2, 0, 0);
                info.Children.Add(tt);
                Add(g, info, 0);
                bool isF = fl.Contains(w.Process), isI = ig.Contains(w.Process);
                var st = Text(isF ? "плавающее" : isI ? "не трогать" : w.State ?? "", "FMono", 11, isF || isI ? "Sun" : "InkFaint", noWrap: true);
                st.VerticalAlignment = VerticalAlignment.Center; st.Margin = T(12, 0, 12, 0);
                Add(g, st, 1);
                var bp = new StackPanel { Orientation = Orientation.Horizontal };
                var proc = w.Process;
                if (!isF) bp.Children.Add(NewButton("Плавающее", () => AddRuleProcess("rules.float", proc)));
                if (!isI) bp.Children.Add(NewButton("Не трогать", () => AddRuleProcess("rules.ignore", proc)));
                Add(g, bp, 2);
                rows.Add(g);
            }
            if (rows.Count == 0) { var n = Text("Открытых окон не нашлось.", "FUi", 13, "InkFaint"); n.Margin = T(18, 14, 18, 14); rows.Add(n); }
            return Rows(rows);
        }

        // ================================================================ zapret
        UIElement BuildZapret()
        {
            var z = Zapret;
            var btns = new List<UIElement>();
            string state;
            if (!z.Installed) { state = $"не установлен ({z.Dir})"; btns.Add(NewButton("Установить", () => SaveDraft(zapretInstall: true))); }
            else if (z.Status == null) state = "скачан, служба не создана";
            else
            {
                state = (z.Running ? "работает" : z.Off ? "выключен" : "остановлен") + " · " + z.Current;
                // on/off right away (not via Save): off = stopped and does not start with Windows; zapret.ps1 asks UAC
                var sw = new ToggleButton
                {
                    Style = St("RyoSwitch"), IsChecked = z.Running, IsEnabled = !z.Busy, Margin = T(0, 0, 12, 0), VerticalAlignment = VerticalAlignment.Center,
                    ToolTip = "Вкл - работает и запускается с Windows. Выкл - остановлен и не запускается, пока не включишь. Спросит права администратора."
                };
                sw.Click += (s, e) =>
                {
                    var on = sw.IsChecked == true;
                    if (Job != null || Zapret.Busy) { SetStatus("Подожди, ещё применяю", "Sun"); sw.IsChecked = !on; return; }
                    StartZapretJob(on ? "on" : "off", on ? "включение zapret" : "выключение zapret");
                };
                btns.Add(sw);
            }
            if (z.Installed) btns.Add(NewButton("service.bat", () => Sys.Open(Path.Combine(Zapret.Dir, "service.bat")), tip: "Меню zapret: удаление, игровой фильтр, ipset, диагностика"));
            if (z.Version.Length > 0) state += " · v" + z.Version;
            var st = z.State;
            if (z.Busy && Json.Str(st, "progress").Length > 0) state = (Json.Str(st, "running") == "update" ? "обновление" : "подбор") + " · " + Json.Str(st, "progress");
            var sp = new StackPanel();
            sp.Children.Add(StatusRow("zapret", z.Running, state, btns));
            if (Json.Str(st, "message").Length > 0)
            {
                var note = Text($"{Sys.When(Json.Str(st, "messageAt"))} · {Json.Str(st, "message")}", "FMono", 11, V.Bool(Json.Get(st, "messageOk")) ? "InkDim" : "Sun");
                note.Margin = T(38, 0, 18, 12);
                sp.Children.Add(note);
            }
            return sp;
        }

        /// zapret.ps1 in the background; it asks UAC itself for what needs admin and writes progress to <state>\zapret\state.json
        void StartZapretJob(string command, string what)
        {
            if (Zapret.Busy) { SetStatus("zapret уже занят: обновление или подбор идёт в фоне", "Sun"); return; }
            JobProgress = true;
            StartBackground(new[] { $"& {Sys.Q(R.M("zapret", "zapret.ps1"))} {command} -Dir {Sys.Q(Zapret.Dir)}", "if ($LASTEXITCODE) { $failed = $true }" }, what);
        }

        UIElement BuildZapretTune()
        {
            var z = Zapret;
            var desc = "Проверяет каждую стратегию на YouTube, Discord, Google и Cloudflare (utils\\targets.txt) и ставит ту, с которой открывается больше всего. 2-3 минуты, zapret на это время выключен. Спросит права администратора.";
            var t = Json.Get(z.State, "tune");
            if (Json.Str(t, "best").Length > 0)
                desc += $"\nПоследний подбор {Sys.When(Json.Str(t, "at"))}: {Json.Str(t, "best")} · {Json.Str(t, "score")}/{Json.Str(t, "max")} проверок (без zapret {Json.Str(t, "baseline")}/{Json.Str(t, "max")}).";
            var b = NewButton("Подобрать", () => StartZapretJob("tune", "подбор стратегии zapret"), tip: "Перебрать все general*.bat и оставить лучшую");
            b.IsEnabled = z.Installed && !z.Busy;
            return RowShell("Подобрать автоматически", desc, b);
        }

        UIElement BuildZapretVersion()
        {
            var z = Zapret;
            var latest = Json.Str(z.State, "latest");
            var newer = z.Version.Length > 0 && latest.Length > 0 && ZapretInfo.Compare(latest, z.Version) > 0;
            var label = !z.Installed ? "zapret не установлен" : newer ? $"Есть новая версия: {z.Version} -> {latest}" : "Установлена " + (z.Version.Length > 0 ? z.Version : "?");
            var desc = latest.Length > 0 ? $"Последняя на GitHub: {latest}, проверено {Sys.When(Json.Str(z.State, "checked"))}." : "Ещё не проверялось.";
            desc += " Обновление ставит новый релиз Flowseal поверх, сохраняет свои списки (*-user.txt), режим ipset и игровой фильтр и пересоздаёт службу с той же стратегией.";
            var bp = new StackPanel { Orientation = Orientation.Horizontal };
            var bc = NewButton("Проверить", () => StartZapretJob("check", "проверка версии zapret"), tip: "Спросить GitHub, ничего не меняя");
            var bu = NewButton("Обновить", () => StartZapretJob("update", "обновление zapret"), primary: newer, tip: "Спросит права администратора");
            bc.IsEnabled = !z.Busy; bu.IsEnabled = z.Installed && !z.Busy;
            bp.Children.Add(bc); bp.Children.Add(bu);
            return RowShell(label, desc, bp);
        }

        // ============================================================ autostart
        /// programs at logon: the switches are draft keys start.<id> (applied by Save); adding / removing an own entry is immediate
        UIElement BuildStartupApps()
        {
            var rows = new List<UIElement>();
            foreach (var i in StartupItems)
            {
                var key = "start." + i.Id;
                if (!Draft.Contains(key)) continue;
                var desc = i.Known ? i.Desc : i.Ryoku ? "Добавлено здесь · " + i.Command : i.Desc;
                var ctl = new StackPanel { Orientation = Orientation.Horizontal };
                if (i.Ryoku && !i.Known)
                {
                    var id = i.Id;
                    var rm = NewButton("Убрать", () =>
                    {
                        Startup.Remove(id);
                        Committed.Remove("start." + id); Draft.Remove("start." + id);
                        StartupItems = Startup.Items();
                        SetStatus("Убрано из автозапуска", "Ink");
                        Refresh();
                    }, tip: "Удалить эту запись из автозапуска");
                    rm.Margin = T(0, 0, 14, 0);
                    ctl.Children.Add(rm);
                }
                var sw = NewSwitch(key); sw.VerticalAlignment = VerticalAlignment.Center;
                ctl.Children.Add(sw);
                rows.Add(RowShell(i.Name, desc, ctl));
            }
            var bp = new StackPanel { Orientation = Orientation.Horizontal };
            bp.Children.Add(NewButton("Добавить…", AddStartupProgram, tip: "Программа, скрипт .ps1 / .bat или ярлык"));
            bp.Children.Add(NewButton("Папка", () => Sys.Open("explorer.exe", Q(Startup.Folder)), tip: "Папка «Автозагрузка»"));
            bp.Children.Add(NewButton("Диспетчер", () => Sys.Open("taskmgr.exe", "/0 /startup"), tip: "Диспетчер задач → Автозагрузка: там же программы для всех пользователей"));
            rows.Add(RowShell("Своя программа", "Любой .exe, скрипт .ps1 / .bat или ярлык. Добавляется сразу, переключатели выше применяются по «Сохранить». Выключенная запись программы не удаляется - её можно включить обратно.", bp));
            return Rows(rows);
        }
        void AddStartupProgram()
        {
            var dlg = new Microsoft.Win32.OpenFileDialog
            {
                Title = "Что запускать при входе в Windows", Filter = "Программы и скрипты|*.exe;*.lnk;*.bat;*.cmd;*.ps1|Все файлы|*.*",
                InitialDirectory = Sys.Env("ProgramFiles"), DereferenceLinks = false
            };
            if (dlg.ShowDialog(this) != true) return;
            var id = Startup.Add(dlg.FileName);
            StartupItems = Startup.Items();
            Committed["start." + id] = true; Draft["start." + id] = true;
            SetStatus("В автозапуске: " + Path.GetFileNameWithoutExtension(dlg.FileName), "Ink");
            Refresh();
        }

        // ============================================================ the rest
        static bool HiddifyInstalled => File.Exists(Path.Combine(Sys.Env("ProgramFiles"), @"Hiddify\Hiddify.exe")) || File.Exists(Path.Combine(Sys.Env("LOCALAPPDATA"), @"Programs\Hiddify\Hiddify.exe"));

        UIElement BuildVpn()
        {
            if (!HiddifyInstalled) return StatusRow("Hiddify", false, "не установлен (install.ps1 ставит его с программами)", null);
            var st = Json.ReadFile(R.C("vpn", "status.json"));
            var agent = Tasks.Exists("Ryoku VPN");
            string state;
            switch (Json.Str(st, "state"))
            {
                case "on": state = $"подключён · {Json.Str(st, "text").ToLower()} · {Json.Str(st, "alt")}"; break;
                case "off": state = "не подключён"; break;
                case "closed": state = "не запущен"; break;
                default: state = "нет данных"; break;
            }
            var vbs = R.M("vpn", "vpn-cmd.vbs");
            var btns = new List<UIElement> { NewButton("Hiddify", () => Sys.Open("wscript.exe", $"{Q(vbs)} open"), tip: "Подключение, подписки, TUN и правила") };
            if (agent) btns.Add(NewButton("Серверы", () => Sys.Open("wscript.exe", $"{Q(vbs)} show"), tip: "Мини-окно: серверы активного профиля, пинг"));
            else btns.Add(NewButton("Включить", () => Sys.Open(Sys.PowerShell, $"-NoProfile -ExecutionPolicy Bypass -File {Q(R.M("vpn", "vpn.ps1"))} install"), tip: "Агент при входе для виджета на баре; уберёт старый Ryoku Xray"));
            return StatusRow("Hiddify", Json.Str(st, "state") == "on", state, btns);
        }

        UIElement BuildGames()
        {
            int p = 0, c = 0;
            try { foreach (var l in File.ReadLines(R.C("games.detected.txt"))) { if (l.StartsWith("p:")) p++; else if (l.StartsWith("c:")) c++; } } catch { }
            var desc = $"{p} {Sys.Plural(p, "процесс", "процесса", "процессов")} из папок Steam, Riot, Epic, EA, GOG, Xbox и {c} {Sys.Plural(c, "класс", "класса", "классов")} окон движков.";
            return RowShell("Найдено автоматически", desc, NewButton("Пересканировать", () => StartBackground(new[] { $"& {Sys.Q(R.P("ryomat.ps1"))} apply" }, "поиск игр")));
        }

        UIElement BuildWindhawk()
        {
            const string wh = @"C:\Program Files\Windhawk\windhawk.exe";
            var mod = Reg.Exists(@"HKLM\SOFTWARE\Windhawk\Engine\Mods\windows-11-file-explorer-styler");
            var btns = new List<UIElement>();
            string state;
            if (File.Exists(wh))
            {
                if (mod)
                {
                    btns.Add(NewButton("Записать тему", () => StartBackground(new[] { $"& {Sys.Q(R.P("windhawk-explorer.ps1"))}" }, "тема проводника"), tip: "Спросит права администратора: настройки мода в HKLM"));
                    btns.Add(NewButton("Сбросить", () => StartBackground(new[] { $"& {Sys.Q(R.P("windhawk-explorer.ps1"))} -Reset" }, "сброс темы проводника")));
                }
                btns.Add(NewButton("Windhawk", () => Sys.Open(wh)));
                state = mod ? "мод File Explorer Styler установлен" : "мод не установлен: Обзор -> File Explorer Styler";
            }
            else state = "Windhawk не установлен";
            var sp = new StackPanel();
            sp.Children.Add(StatusRow("File Explorer Styler", mod, state, btns));
            var note = Text("Акцент проводник берёт из SystemAccentColor, поэтому меняет цвет вместе с обоями сам. Записывать тему нужно один раз или после правки шаблона.", "FUi", 12.5, "InkFaint");
            note.Margin = T(18, 0, 18, 14);
            sp.Children.Add(note);
            return sp;
        }
    }
}
