using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace Ryoku.Settings
{
    partial class MainWindow
    {
        // ============================================================= overview
        void BuildOverview(Panel panel)
        {
            var s = Scheme();
            // hero: wallpaper + palette strip
            var hero = NewGrid("Auto", "*");
            var thumb = s != null ? Thumb(Json.Str(s, "image"), 300) : null;
            if (thumb != null) { thumb.Margin = T(0, 0, 24, 0); Add(hero, thumb, 0); }
            var hs = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
            hs.Children.Add(Label("Палитра", "InkFaint", 9.5));
            var nt = Text(SourceName(s), "FDisplay", 22, "Ink"); nt.Margin = T(0, 6, 0, 4); hs.Children.Add(nt);
            if (s != null)
            {
                var mt = Text($"{Json.Str(s, "type")} · {Json.Str(s, "mode")}", "FMono", 11, "InkFaint"); mt.Margin = T(0, 0, 0, 14); hs.Children.Add(mt);
                hs.Children.Add(Swatches(new[] { "paper", "keycap", "ink", "ink_faint", "sun", "primary", "secondary", "tertiary" }, Json.Get(s, "colors"), 30));
            }
            Add(hero, hs, 1);
            panel.Children.Add(Heading("Сейчас"));
            panel.Children.Add(Card(hero, T(18, 18, 18, 8)));

            // dossier (WMI, collected in the background since the window opened; fills in when it arrives)
            panel.Children.Add(Heading("Машина"));
            var dossier = new ContentControl { Content = RowsCard(new UIElement[] { Text("Собираю сведения…", "FUi", 13, "InkFaint") }) };
            ((FrameworkElement)((Border)dossier.Content).Child).Margin = T(18, 12, 18, 12);
            panel.Children.Add(dossier);
            void Fill(List<KeyValuePair<string, string>> d)
            {
                var rows = new List<UIElement>();
                foreach (var kv in d ?? new List<KeyValuePair<string, string>>())
                {
                    var g = NewGrid("160", "*"); g.Margin = T(18, 10, 18, 10);
                    Add(g, Label(kv.Key, "InkFaint", 10), 0);
                    Add(g, Text(kv.Value, "FUi", 14, "Ink"), 1);
                    rows.Add(g);
                }
                dossier.Content = RowsCard(rows);
            }
            if (_dossierTask.IsCompleted) Fill(SafeResult(_dossierTask));
            else _dossierTask.ContinueWith(t => Dispatcher.BeginInvoke(new Action(() => Fill(SafeResult(t)))));

            // components
            var glaze = Sys.ProcessRunning("glazewm");
            var yasb = Sys.ProcessRunning("yasb");
            var wpT = Tasks.State("Ryoku Wallpaper");
            var gmT = Tasks.State("Ryoku Game Mode");
            var z = Zapret;
            var comp = new List<UIElement>();
            var gb = glaze
                ? new UIElement[] { NewButton("Перечитать", () => { Sys.Capture(Machine.GlazeCli, "command wm-reload-config"); SetStatus("GlazeWM перечитал конфиг", "Ink"); }) }
                : new UIElement[] { NewButton("Запустить", () => { Sys.Open(Machine.GlazeExe, "start"); System.Threading.Thread.Sleep(800); Refresh(); }) };
            comp.Add(StatusRow("GlazeWM", glaze, glaze ? "работает" : "не запущен", gb));
            comp.Add(StatusRow("YASB", yasb, yasb ? "работает" : "не запущен (его поднимает GlazeWM)", null));
            comp.Add(StatusRow("Слежение за обоями", wpT == "Running", wpT == null ? "выключено" : wpT.ToLower(), null));
            comp.Add(StatusRow("Игровой режим", gmT == "Running", gmT == null ? "выключен" : gmT.ToLower(), null));
            var agent = Sys.ProcessRunning("RyokuAgent");
            comp.Add(StatusRow("Ryoku Agent", agent, agent ? "работает · двойной пробел, тихая панель задач" : "не запущен",
                agent ? null : new UIElement[] { NewButton("Запустить", () => StartBackground(new[] { $". {Sys.Q(R.P("lib", "autostart.ps1"))}; Start-RyokuAgent" }, "Ryoku Agent")) }));
            comp.Add(StatusRow("zapret", z.Running, !z.Installed ? "не установлен" : z.Status != null ? (z.Off ? "выключен" : z.Status.ToLower()) + " · " + z.Current : "служба не создана", null));
            panel.Children.Add(Heading("Части rice"));
            panel.Children.Add(RowsCard(comp));

            // quick actions
            var qa = new WrapPanel { Margin = T(18, 16, 18, 8) };
            foreach (var b in new[]
            {
                NewButton("Перерисовать всё", () => StartBackground(new[] { $"& {Sys.Q(R.P("ryomat.ps1"))} apply" }, "все конфиги"), tip: "ryomat apply: заново собрать конфиги из текущей схемы"),
                NewButton("Папка rice", () => Sys.Open("explorer.exe", Q(R.Root))),
                NewButton("README", () => Sys.Open(R.P("README.md"))),
                NewButton("Переустановить", () => Sys.Open(R.P("install.cmd")), tip: "install.cmd: доставит недостающее, готовое пропустит"),
            }) { b.Margin = T(0, 0, 8, 8); qa.Children.Add(b); }
            panel.Children.Add(Heading("Действия"));
            panel.Children.Add(Card(qa, new Thickness(0)));
        }

        // ================================================================ about
        void BuildAbout(Panel panel)
        {
            var txt = new[]
            {
                ("Ryoku", "Оригинал для Linux от Ryoku-dev: Hyprland, Quickshell, matugen. Отсюда стиль «бумага и тушь», печать 力 и этот Hub.", "https://github.com/Ryoku-dev/ryoku"),
                ("GlazeWM", "Тайлинговый менеджер окон вместо Hyprland.", "https://github.com/glzr-io/glazewm"),
                ("YASB", "Бар вместо Quickshell «Orpheus».", "https://github.com/amnweb/yasb"),
                ("ryomat", "Свой генератор палитры из обоев вместо matugen: OKLab, k-means, роли Material 3.", ""),
                ("starship · fastfetch · NvLight", "Промпт, приветствие и Neovim в тех же цветах.", "https://github.com/Alt-Entros/NvLight"),
                ("zapret", "Flowseal/zapret-discord-youtube.", "https://github.com/Flowseal/zapret-discord-youtube"),
            };
            var rows = txt.Select(t => (UIElement)RowShell(t.Item1, t.Item2, t.Item3.Length > 0 ? NewButton("GitHub", () => Sys.Open(t.Item3)) : null)).ToList();
            panel.Children.Add(Heading("Из чего собрано"));
            panel.Children.Add(RowsCard(rows));

            var keys = new[]
            {
                ("Alt+,", "эти настройки"), ("Alt+Enter", "Windows Terminal"), ("Alt+E", "проводник"), ("Alt+H J K L", "фокус"),
                ("Alt+Shift+H J K L", "переместить окно"), ("Alt+1…9", "воркспейс"), ("Alt+Shift+1…9", "перенести окно"), ("Alt+Q", "закрыть окно"),
                ("Alt+F · Alt+T", "fullscreen · tiling"), ("Alt+Shift+Space", "floating"), ("Alt+V", "направление тайлинга"), ("Alt+R", "ресайз (Esc - выход)"),
                ("Alt+Shift+P", "пауза WM"), ("Alt+Shift+R", "перечитать конфиг"),
            };
            var kr = new List<UIElement>();
            foreach (var (k, d) in keys)
            {
                var g = NewGrid("200", "*"); g.Margin = T(18, 9, 18, 9);
                Add(g, Text(k, "FMono", 12, "Ink", noWrap: true), 0);
                Add(g, Text(d, "FUi", 13.5, "InkDim"), 1);
                kr.Add(g);
            }
            panel.Children.Add(Heading("Клавиши"));
            panel.Children.Add(RowsCard(kr));
            var ver = System.Reflection.Assembly.GetExecutingAssembly().GetName().Version;
            var foot = Text($"Ryoku for Windows · Ryoku Settings {ver.Major}.{ver.Minor}.{ver.Build} · {R.Root}", "FMono", 10.5, "InkFaint"); foot.Margin = T(2, 24, 0, 0);
            panel.Children.Add(foot);
        }

        // ============================================================= programs
        static readonly Dictionary<string, string> PkgInfo = new Dictionary<string, string>
        {
            ["glazewm"] = "Тайлинговый менеджер окон, сердце rice.", ["yasb"] = "Бар сверху: печать 力, воркспейсы, часы.",
            ["starship"] = "Промпт 力 в PowerShell.", ["fastfetch"] = "Приветствие с логотипом и сведениями о системе.",
            ["terminal"] = "Терминал со схемой Ryoku.", ["pwsh"] = "PowerShell 7 (MSI): на нём работают терминал nvim и скрипты.", ["git"] = "Нужен NvLight и плагинам.",
            ["powertoys"] = "PowerToys Run и Command Palette в цвет акцента.", ["windhawk"] = "Моды Windows: тема Ryoku для проводника.",
            ["neovim"] = "Редактор с конфигом NvLight и темой ryoku.", ["ripgrep"] = "Поиск по тексту для nvim.", ["fd"] = "Поиск файлов для nvim.",
            ["lazygit"] = "Git в терминале, открывается из nvim.", ["node"] = "Нужен LSP-серверам Mason.", ["gcc"] = "Компилятор: собирает парсеры treesitter (CC=gcc).",
            ["7zip"] = "Mason распаковывает им архивы .gz.", ["vcredist"] = "Среда выполнения C++ для игр и программ.",
            ["chrome"] = "Браузер.", ["steam"] = "Игры, Wallpaper Engine.", ["hiddify"] = "VPN-клиент.", ["afterburner"] = "Разгон и мониторинг видеокарты.",
            ["discord"] = "Ставится в профиль, без прав администратора.", ["ayugram"] = "Клиент Telegram, ярлык в «Пуске».", ["riot"] = "Riot Client и League of Legends.",
            ["fonts"] = "Нужны бару, терминалу, промпту и этому окну.", ["nvlight"] = "Конфиг Neovim; тема ryoku подключается сама.",
            ["zapret"] = "Обход замедления YouTube и Discord, служба Windows.",
        };
        static readonly (string, string)[] PkgGroups = { ("core", "Основа rice"), ("extra", "Дополнения"), ("nvim", "Neovim"), ("apps", "Программы") };

        // winget export lists everything winget can see: one call instead of a 'winget list' per program
        HashSet<string> Installed;
        Process Scan;
        bool RescanAfter;
        void StartWingetScan()
        {
            if (Scan != null) return;
            var winget = Sys.Which("winget.exe");
            if (winget == null) { Installed = new HashSet<string>(); return; }
            var f = R.C("winget-export.json");
            try { File.Delete(f); } catch { }
            try
            {
                Scan = Process.Start(new ProcessStartInfo(winget, $"export -o \"{f}\" --accept-source-agreements --disable-interactivity") { UseShellExecute = false, CreateNoWindow = true });
                Scan.EnableRaisingEvents = true;
                Scan.Exited += (s, e) => Dispatcher.BeginInvoke(new Action(() =>
                {
                    Scan = null;
                    var ids = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                    var j = Json.ReadFile(f);
                    foreach (var src in Json.Arr(j, "Sources")) foreach (var p in Json.Arr(src, "Packages")) ids.Add(Json.Str(p, "PackageIdentifier"));
                    Installed = ids;
                    if (Current == "apps" && Search.Text.Length == 0) Refresh();
                }));
            }
            catch { Installed = new HashSet<string>(); Scan = null; }
        }

        /// every program with its state: the quick probe first, winget export once it has arrived
        List<Package> ProgramState()
        {
            var list = Packages.All();
            foreach (var p in list)
            {
                p.Ok = Packages.Probe(p);
                if (!p.Ok && Installed != null && !p.WixOnly) p.Ok = Installed.Contains(p.Id);
            }
            list.Add(new Package { Key = "fonts", Name = "Шрифты", Id = "Space Grotesk · Fraunces · SpaceMono NF · Noto Sans JP", Group = "core", Ok = Packages.FontsInstalled() });
            list.Add(new Package { Key = "nvlight", Name = "NvLight", Id = "Alt-Entros/NvLight", Group = "nvim", Ok = Directory.Exists(Path.Combine(Sys.Env("LOCALAPPDATA"), "nvim")) });
            list.Add(new Package { Key = "zapret", Name = "zapret", Id = "Flowseal/zapret-discord-youtube", Group = "apps", Ok = Zapret.Installed });
            return list;
        }

        void InstallPrograms(IEnumerable<string> keys, string what)
        {
            var k = keys.ToList();
            if (k.Count == 0) return;
            RescanAfter = true;
            StartBackground(new[] { $"& {Sys.Q(R.P("install.ps1"))} -Only {Sys.Q(string.Join(",", k))}", "if ($LASTEXITCODE) { $failed = $true }" }, what);
        }

        Grid ProgramRow(Package item)
        {
            var g = NewGrid("Auto", "*", "Auto", "Auto"); g.Margin = T(18, 11, 18, 11);
            Add(g, Dot(item.Ok ? "Ink" : "InkFaint"), 0);
            var sp = new StackPanel();
            sp.Children.Add(Text(item.Name, "FUi", 15, item.Ok ? "Ink" : "InkDim", "Medium", true));
            if (PkgInfo.TryGetValue(item.Key, out var info)) { var d = Text(info, "FUi", 12.5, "InkFaint"); d.Margin = T(0, 2, 0, 0); sp.Children.Add(d); }
            Add(g, sp, 1);
            var id = Text(item.Id, "FMono", 10.5, "InkFaint", noWrap: true);
            id.VerticalAlignment = VerticalAlignment.Center; id.Margin = T(16, 0, 12, 0); id.MaxWidth = 260; id.TextTrimming = TextTrimming.CharacterEllipsis;
            Add(g, id, 2);
            if (item.Ok)
            {
                var st = Text("стоит", "FMono", 11, "InkDim", noWrap: true);
                st.VerticalAlignment = VerticalAlignment.Center; st.Width = 110; st.TextAlignment = TextAlignment.Right;
                Add(g, st, 3);
            }
            else
            {
                var b = NewButton("Установить", () => InstallPrograms(new[] { item.Key }, item.Name));
                b.MinWidth = 110;
                Add(g, b, 3);
            }
            return g;
        }

        void BuildApps(Panel panel)
        {
            if (Installed == null) StartWingetScan();
            var items = ProgramState();
            var missing = items.Where(i => !i.Ok).ToList();
            var core = missing.Where(i => i.Group == "core").ToList();

            var g = NewGrid("*", "Auto"); g.Margin = T(18, 16, 18, 16);
            var left = new StackPanel();
            left.Children.Add(Text($"Стоит {items.Count(i => i.Ok)} из {items.Count}", "FDisplay", 22, "Ink"));
            string note;
            if (Scan != null) note = "Сверяюсь со списком winget…";
            else if (missing.Count == 0) note = "Всё на месте.";
            else if (core.Count > 0) note = "Основе rice не хватает: " + string.Join(", ", core.Select(c => c.Name)) + ".";
            else note = "Основа rice на месте, остальное - по желанию.";
            var n = Text(note, "FUi", 13, core.Count > 0 ? "Ink" : "InkFaint"); n.Margin = T(0, 6, 0, 0);
            left.Children.Add(n);
            Add(g, left, 0);
            var bp = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            if (core.Count > 0) bp.Children.Add(NewButton($"Установить основу ({core.Count})", () => InstallPrograms(core.Select(c => c.Key), "основа rice"), primary: true, tip: "Без этого rice не работает"));
            if (missing.Count > 0) bp.Children.Add(NewButton($"Всё недостающее ({missing.Count})", () => InstallPrograms(missing.Select(c => c.Key), "все программы"), tip: "Одним заходом и одним запросом прав администратора"));
            bp.Children.Add(NewButton("Проверить", () => { Installed = null; Zapret = ZapretInfo.Read(); ShowPage("apps"); }, tip: "Заново сверить со списком winget"));
            Add(g, bp, 1);
            panel.Children.Add(Heading("Итого"));
            panel.Children.Add(Card(g, new Thickness(0)));

            foreach (var (grp, title) in PkgGroups)
            {
                var inGroup = items.Where(i => i.Group == grp).ToList();
                if (inGroup.Count == 0) continue;
                panel.Children.Add(Heading($"{title}   {inGroup.Count(i => i.Ok)} / {inGroup.Count}"));
                panel.Children.Add(RowsCard(inGroup.Select(i => (UIElement)ProgramRow(i))));
            }
            var foot = Text("Ставит install.ps1 -Only <что выбрано>: тот же код, что и полная установка, только без настроек системы и конфигов. Лог - кнопка LOG вверху.", "FUi", 12.5, "InkFaint");
            foot.Margin = T(2, 18, 0, 0);
            panel.Children.Add(foot);
        }

        // =========================================================== wallpapers
        static string WpDir => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyPictures), "Wallpapers");
        static string WpBlapples => Path.Combine(WpDir, "Blapples");
        const string WpRaw = "https://raw.githubusercontent.com/Blapples/wallpapers/main/";
        static string WpManifestFile => R.C("blapples-manifest.json");
        static readonly string[] WpExt = { ".jpg", ".jpeg", ".png", ".bmp", ".gif", ".webp" };
        string WpView = "collection", WpSort = "new";
        int WpShown = 36;
        List<object> WpManifest, WpOrder;
        bool WpFetching;
        static readonly Random Rnd = new Random();

        void StartManifestFetch()
        {
            if (WpFetching) return;
            WpFetching = true;
            Task.Run(() =>
            {
                var tmp = WpManifestFile + ".part";
                try
                {
                    ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
                    using (var wc = new WebClient()) { wc.Headers[HttpRequestHeader.UserAgent] = "ryoku-settings"; wc.DownloadFile(WpRaw + "manifest.json", tmp); }
                    if (File.Exists(WpManifestFile)) File.Delete(WpManifestFile);
                    File.Move(tmp, WpManifestFile);
                }
                catch { try { File.Delete(tmp); } catch { } }
            }).ContinueWith(_ => Dispatcher.BeginInvoke(new Action(() =>
            {
                WpFetching = false; WpManifest = null; WpOrder = null;
                if (Current == "wallpapers" && Search.Text.Length == 0) Refresh();
            })));
        }
        List<object> GetWpManifest()
        {
            if (WpManifest != null) return WpManifest;
            var fresh = File.Exists(WpManifestFile) && (DateTime.Now - File.GetLastWriteTime(WpManifestFile)).TotalHours < 12;
            if (!fresh) StartManifestFetch();
            if (File.Exists(WpManifestFile)) { var w = Json.Arr(Json.ReadFile(WpManifestFile), "wallpapers").ToList(); if (w.Count > 0) WpManifest = w; }
            return WpManifest;
        }
        static string WpThumbUrl(string name) => WpRaw + "thumbnails/thumb_" + Uri.EscapeDataString(Path.GetFileNameWithoutExtension(name)) + ".webp";
        static string WpFullUrl(string name) => WpRaw + Uri.EscapeDataString(name);

        /// lines for the background runner: (download), webp -> png (ryomat reads jpg/png/bmp/gif), palette + wallpaper
        static string[] WpApplyLines(string file, string url)
        {
            var lines = new List<string>();
            if (url != null)
            {
                lines.Add($"New-Item -ItemType Directory -Force {Sys.Q(Path.GetDirectoryName(file))} | Out-Null");
                lines.Add($"if (-not (Test-Path -LiteralPath {Sys.Q(file)})) {{ Invoke-WebRequest -Uri {Sys.Q(url)} -OutFile {Sys.Q(file + ".part")} -UseBasicParsing; Move-Item -LiteralPath {Sys.Q(file + ".part")} {Sys.Q(file)} -Force }}");
            }
            var img = file;
            if (file.EndsWith(".webp", StringComparison.OrdinalIgnoreCase))
            {
                img = Path.ChangeExtension(file, ".png");
                lines.Add($"if (-not (Test-Path -LiteralPath {Sys.Q(img)})) {{ Add-Type -AssemblyName PresentationCore; $d = [System.Windows.Media.Imaging.BitmapDecoder]::Create([Uri]{Sys.Q(file)}, 'None', 'OnLoad'); $e = [System.Windows.Media.Imaging.PngBitmapEncoder]::new(); $e.Frames.Add($d.Frames[0]); $fs = [IO.File]::Create({Sys.Q(img)}); $e.Save($fs); $fs.Close() }}");
            }
            lines.Add($"& {Sys.Q(R.P("ryomat.ps1"))} image {Sys.Q(img)} -SetWallpaper");
            return lines.ToArray();
        }
        void SetWpCollection(string name) => StartBackground(WpApplyLines(Path.Combine(WpBlapples, name), WpFullUrl(name)), "обои " + Path.GetFileNameWithoutExtension(name));
        void SetWpLocal(string file) => StartBackground(WpApplyLines(file, null), "обои " + Path.GetFileNameWithoutExtension(file));

        Border WpTile(string thumb, string caption, Action action, bool current, string tip)
        {
            var tile = new Border { Width = 236, Margin = T(0, 0, 14, 14), CornerRadius = new CornerRadius(6), BorderThickness = new Thickness(2), Cursor = Cursors.Hand, ToolTip = tip };
            Res(tile, Border.BorderBrushProperty, current ? "Sun" : "LineSoft");
            Res(tile, Border.BackgroundProperty, "PaperLift");
            var sp = new StackPanel();
            var frame = new Border { Height = 130, ClipToBounds = true, CornerRadius = new CornerRadius(4) };
            Res(frame, Border.BackgroundProperty, "Keycap");
            try
            {
                var bi = new BitmapImage();
                bi.BeginInit(); bi.UriSource = new Uri(thumb); bi.DecodePixelWidth = 464; bi.EndInit();
                frame.Child = new Image { Source = bi, Stretch = Stretch.UniformToFill };
            }
            catch { }
            sp.Children.Add(frame);
            var cap = Text(caption, "FMono", 10, current ? "Sun" : "InkFaint", noWrap: true); cap.TextTrimming = TextTrimming.CharacterEllipsis; cap.Margin = T(8, 6, 8, 7);
            sp.Children.Add(cap);
            tile.Child = sp;
            tile.MouseEnter += (s, e) => { if (!current) Res(tile, Border.BorderBrushProperty, "LineStrong"); };
            tile.MouseLeave += (s, e) => { if (!current) Res(tile, Border.BorderBrushProperty, "LineSoft"); };
            tile.MouseLeftButtonUp += (s, e) => { try { action(); } catch (Exception ex) { ShowFailure(ex); } };
            return tile;
        }

        Border ViewSeg(Func<string> get, Action<string> set, params Opt[] opts)
        {
            var box = new Border { CornerRadius = new CornerRadius(6), BorderThickness = new Thickness(1), Padding = new Thickness(2), Margin = T(0, 0, 10, 0) };
            Res(box, Border.BorderBrushProperty, "LineSoft");
            var sp = new StackPanel { Orientation = Orientation.Horizontal };
            var group = "view-" + Guid.NewGuid().ToString("N");
            foreach (var o in opts)
            {
                var rb = new RadioButton { Style = St("RyoSeg"), GroupName = group, Content = o.T, IsChecked = get() == o.V };
                var v = o.V;
                rb.Checked += (s, e) => { if (Syncing) return; set(v); WpShown = 36; WpOrder = null; ShowPage("wallpapers"); };
                sp.Children.Add(rb);
            }
            box.Child = sp;
            return box;
        }

        static List<FileInfo> LocalWallpapers()
        {
            try { return new DirectoryInfo(WpDir).GetFiles("*", SearchOption.AllDirectories).Where(f => WpExt.Contains(f.Extension.ToLowerInvariant())).ToList(); }
            catch { return new List<FileInfo>(); }
        }

        void BuildWallpapers(Panel panel)
        {
            var current = Json.Str(Scheme(), "image");
            // toolbar
            var bar = new WrapPanel { Margin = T(0, 26, 0, 0) };
            bar.Children.Add(ViewSeg(() => WpView, v => WpView = v, new Opt("collection", "Blapples"), new Opt("local", "мои обои")));
            if (WpView == "collection") bar.Children.Add(ViewSeg(() => WpSort, v => WpSort = v, new Opt("new", "новые"), new Opt("old", "старые"), new Opt("az", "А–Я")));
            bar.Children.Add(NewButton("Наугад", () =>
            {
                if (WpView == "local") { var f = LocalWallpapers(); if (f.Count > 0) SetWpLocal(f[Rnd.Next(f.Count)].FullName); }
                else { var m = GetWpManifest(); if (m != null && m.Count > 0) SetWpCollection(Json.Str(m[Rnd.Next(m.Count)], "filename")); }
            }, tip: "Случайные обои и палитра из них"));
            bar.Children.Add(NewButton("Папка", () => { Directory.CreateDirectory(WpDir); Sys.Open("explorer.exe", Q(WpDir)); }, tip: WpDir));
            if (WpView == "collection") bar.Children.Add(NewButton("Обновить", () => { try { File.Delete(WpManifestFile); } catch { } WpManifest = null; WpOrder = null; ShowPage("wallpapers"); }, tip: "Заново скачать список коллекции"));
            panel.Children.Add(bar);

            if (Sys.ProcessRunning("wallpaper32", "wallpaper64"))
            {
                var we = NewGrid("*", "Auto"); we.Margin = T(18, 12, 18, 12);
                Add(we, Text("Wallpaper Engine запущен: его обои рисуются поверх обычных. Палитра поменяется, а картинку на столе закроет WE.", "FUi", 13, "InkDim"), 0);
                Add(we, NewButton("Закрыть WE", () =>
                {
                    foreach (var n in new[] { "wallpaper32", "wallpaper64", "ui32" }) foreach (var p in Process.GetProcessesByName(n)) { try { p.Kill(); } catch { } }
                    ShowPage("wallpapers");
                }), 1);
                var c = Card(we, new Thickness(0)); c.Margin = T(0, 16, 0, 0);
                panel.Children.Add(c);
            }

            var items = new List<(string Thumb, string Caption, Action Run, bool Current, string Tip)>();
            string headText;
            if (WpView == "local")
            {
                var files = LocalWallpapers().OrderByDescending(f => f.LastWriteTime).ToList();
                // a webp converted to png sits next to it - show one of the two
                files = files.Where(f => !(f.Extension.Equals(".png", StringComparison.OrdinalIgnoreCase) && File.Exists(Path.ChangeExtension(f.FullName, ".webp")))).ToList();
                foreach (var f in files)
                {
                    var isB = string.Equals(f.DirectoryName, WpBlapples, StringComparison.OrdinalIgnoreCase);
                    var cur = current == f.FullName || current == Path.ChangeExtension(f.FullName, ".png");
                    var full = f.FullName;
                    items.Add((isB ? WpThumbUrl(f.Name) : f.FullName, Path.GetFileNameWithoutExtension(f.Name), () => SetWpLocal(full), cur, f.FullName));
                }
                headText = $"Мои обои · {files.Count} · {WpDir}";
            }
            else
            {
                var m = GetWpManifest();
                if (m == null)
                {
                    var n = Text(WpFetching ? "Загружаю список коллекции…" : "Список коллекции не загрузился. Проверь интернет и нажми «Обновить».", "FUi", 14, "InkFaint");
                    n.Margin = T(2, 30, 0, 0);
                    panel.Children.Add(n);
                    return;
                }
                if (WpOrder == null)
                    WpOrder = WpSort == "old" ? m.OrderBy(w => Json.Str(w, "date"), StringComparer.Ordinal).ThenBy(w => Json.Str(w, "filename"), StringComparer.Ordinal).ToList()
                            : WpSort == "az" ? m.OrderBy(w => Json.Str(w, "filename"), StringComparer.CurrentCultureIgnoreCase).ToList()
                            : m.ToList();
                foreach (var w in WpOrder)
                {
                    var name = Json.Str(w, "filename");
                    var local = Path.Combine(WpBlapples, name);
                    var cur = current == local || current == Path.ChangeExtension(local, ".png");
                    var have = File.Exists(local);
                    var date = Json.Str(w, "date");
                    var tip = name + (date.Length >= 10 ? "  ·  " + date.Substring(0, 10) : "") + (have ? "  ·  уже скачан" : "");
                    items.Add((WpThumbUrl(name), (have ? "• " : "") + Path.GetFileNameWithoutExtension(name), () => SetWpCollection(name), cur, tip));
                }
                headText = $"Blapples Wallpaper Collection · {m.Count} · клик - скачать, поставить обоями и перекрасить rice";
            }
            var h = Label(headText, "InkFaint", 10.5); h.Margin = T(2, 26, 0, 12);
            panel.Children.Add(h);

            var wrap = new WrapPanel();
            var shown = Math.Min(WpShown, items.Count);
            for (int i = 0; i < shown; i++) { var it = items[i]; wrap.Children.Add(WpTile(it.Thumb, it.Caption, it.Run, it.Current, it.Tip)); }
            panel.Children.Add(wrap);
            if (items.Count == 0)
                panel.Children.Add(Text(WpView == "local" ? $"В {WpDir} пока пусто. Выбери что-нибудь в коллекции - скачанное появится здесь." : "Пусто.", "FUi", 13, "InkFaint"));
            if (items.Count > shown)
            {
                var more = NewButton($"Ещё ({shown} из {items.Count})", () => { WpShown += 36; KeepScroll = true; ShowPage("wallpapers"); });
                more.Margin = T(0, 4, 0, 0); more.HorizontalAlignment = HorizontalAlignment.Left;
                panel.Children.Add(more);
            }
            var note = Text("Обои коллекции - из открытого репозитория Blapples/wallpapers, лицензия в нём не указана: для своего рабочего стола. Скачанные лежат в Pictures\\Wallpapers\\Blapples.", "FUi", 12, "InkFaint");
            note.Margin = T(2, 18, 0, 0);
            panel.Children.Add(note);
        }
    }
}
