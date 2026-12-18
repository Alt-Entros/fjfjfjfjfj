using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Data;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using System.Windows.Shell;
using System.Windows.Threading;

namespace Ryoku.Settings
{
    /// Ryoku Settings - the settings window of Ryoku for Windows (a port of the Ryoku Hub, Super+, on Linux).
    /// Edits stay in a draft until SAVE; REVERT drops them, RESET puts the page back to factory values.
    ///   settings.json  GlazeWM / bar / terminal / shell values  -> ryomat renders the templates
    ///   ryomat.json    scheme type, mode, Windows accent         -> ryomat rebuilds the palette
    ///   registry       dark mode, transparency, taskbar, default console, programs at logon
    ///   Task Scheduler wallpaper watcher, game mode; Startup folder: GlazeWM
    ///   zapret service (admin), games.txt
    public partial class MainWindow : Window
    {
        readonly Options Cli;
        string Current = "overview";
        bool Syncing, KeepScroll, Busy;
        string LastError, BusyWhat;

        Bag Committed, Draft, Defaults;
        ZapretInfo Zapret = new ZapretInfo();
        List<StartupItem> StartupItems = new List<StartupItem>();

        readonly Task<List<Monitor>> _monitorsTask = Task.Run(() => Machine.Monitors());
        List<Monitor> _monitors;
        List<Monitor> Monitors => _monitors ?? (_monitors = SafeResult(_monitorsTask) ?? new List<Monitor>());
        readonly Task<List<KeyValuePair<string, string>>> _dossierTask = Task.Run(() => Machine.Dossier());
        static T SafeResult<T>(Task<T> t) where T : class { try { return t.Result; } catch { return null; } }

        Button BtnDiff, BtnReset, BtnRevert, BtnSave;
        readonly Dictionary<string, RadioButton> RailButtons = new Dictionary<string, RadioButton>();

        /// RYOKU_TRACE=1: startup timings to <state>\settings-trace.log
        static readonly bool TraceOn = Environment.GetEnvironmentVariable("RYOKU_TRACE") == "1";
        internal static void Trace(string what)
        {
            if (!TraceOn) return;
            var since = (DateTime.Now - System.Diagnostics.Process.GetCurrentProcess().StartTime).TotalMilliseconds;
            try { File.AppendAllText(R.C("settings-trace.log"), $"{since,7:0} ms  {what}\r\n"); } catch { }
        }

        public MainWindow(Options opt)
        {
            Trace("window ctor");
            Cli = opt;
            InitializeComponent();
            Trace("xaml loaded");
            Resources.MergedDictionaries.Add((ResourceDictionary)Application.LoadComponent(new Uri("/RyokuSettings;component/Styles.xaml", UriKind.Relative)));
            Resources["FUi"] = new FontFamily("Space Grotesk, Segoe UI");
            Resources["FMono"] = new FontFamily("SpaceMono Nerd Font, Cascadia Mono, Consolas");
            Resources["FDisplay"] = new FontFamily("Fraunces, Georgia");
            Resources["FJp"] = new FontFamily("Noto Sans JP, Yu Gothic UI, Meiryo");
            UpdatePalette();

            Trace("styles + palette");
            BuildSchema();
            Defaults = Store.Defaults();
            foreach (var kv in new Dictionary<string, object>
            {
                ["ryomat.type"] = "ryoku", ["ryomat.mode"] = "dark", ["ryomat.accent"] = true, ["ryomat.titleBars"] = false, ["ryomat.cmdpal"] = "accent",
                ["win.dark"] = true, ["win.transparency"] = true, ["win.taskbar"] = true, ["win.console"] = true,
                ["auto.glazewm"] = true, ["auto.wallpaper"] = true, ["auto.gamemode"] = true, ["zapret.strategy"] = "general",
                ["zapret.autoUpdate"] = false, ["zapret.autoStrategy"] = false,
            }) Defaults[kv.Key] = kv.Value;
            Committed = ReadState();
            Draft = Committed.Clone();
            Trace("state read");

            SetupChrome();
            SetupTimers();
            EnsureStartMenuShortcut();
            BuildRail();
            Current = Pages.ContainsKey(opt.Page ?? "") ? opt.Page : "overview";
            ShowPage(Current);
            Trace("page built");
            ContentRendered += (s, e) => Trace("first frame on screen");
            if (opt.Snapshot != null) ContentRendered += (s, e) => RunSnapshot();
        }

        // =============================================================== palette
        static Color ToColor(string hex, double alpha = 1)
        {
            var h = (hex ?? "#000000").TrimStart('#');
            if (h.Length < 6) h = "000000";
            var c = Color.FromRgb(Convert.ToByte(h.Substring(0, 2), 16), Convert.ToByte(h.Substring(2, 2), 16), Convert.ToByte(h.Substring(4, 2), 16));
            c.A = (byte)Math.Round(255 * alpha);
            return c;
        }
        static object Scheme() => Json.ReadFile(R.C("colors.json"));

        /// Ryoku tokens from the current ryomat scheme (signature defaults when there is none)
        void UpdatePalette()
        {
            var s = Scheme();
            var c = new Dictionary<string, string>
            {
                ["paper"] = "#000000", ["paper_lift"] = "#0a0a0a", ["keycap"] = "#17171a", ["ink"] = "#cdc4ba", ["ink_dim"] = "#b0a9a0", ["ink_muted"] = "#958f87",
                ["ink_faint"] = "#7a756e", ["sun"] = "#e2342a", ["inverse_surface"] = "#cdc4ba", ["inverse_on_surface"] = "#000000", ["alert"] = "#e2342a",
            };
            foreach (var k in c.Keys.ToList()) { var v = Json.Str(s, "colors", k); if (v.Length > 0) c[k] = v; }
            var map = new (string, string, double)[]
            {
                ("Paper", c["paper"], 1), ("PaperLift", c["paper_lift"], 1), ("Keycap", c["keycap"], 1),
                ("Ink", c["ink"], 1), ("InkDim", c["ink_dim"], 1), ("InkMuted", c["ink_muted"], 1), ("InkFaint", c["ink_faint"], 1),
                ("Sun", c["sun"], 1), ("SunSoft", c["sun"], 0.18), ("Bone", c["inverse_surface"], 1), ("InkOnBone", c["inverse_on_surface"], 1), ("Alert", c["alert"], 1),
                ("Line", c["ink"], 0.26), ("LineSoft", c["ink"], 0.13), ("LineStrong", c["ink"], 0.42),
                ("Tint5", c["ink"], 0.05), ("Tint10", c["ink"], 0.10), ("Tint16", c["ink"], 0.16),
            };
            // WPF freezes brushes it uses, so a retint swaps in new ones; DynamicResource users pick them up
            foreach (var (k, hex, a) in map) { var b = new SolidColorBrush(ToColor(hex, a)); b.Freeze(); Resources[k] = b; }
        }

        // ============================================================== helpers
        /// WPF has no letter-spacing: tracked capitals for labels, the way Ryoku sets them
        static string Tracked(string s) => (s ?? "").ToUpper().Replace(" ", "  ");
        static void Res(FrameworkElement el, DependencyProperty prop, string key) => el.SetResourceReference(prop, key);
        Style St(string name) => (Style)FindResource(name);

        static TextBlock Text(string text, string font = "FUi", double size = 14, string brush = "Ink", string weight = "Normal", bool noWrap = false)
        {
            var t = new TextBlock { Text = text ?? "", FontSize = size };
            t.FontWeight = weight == "Medium" ? FontWeights.Medium : weight == "Bold" ? FontWeights.Bold : FontWeights.Normal;
            if (!noWrap) t.TextWrapping = TextWrapping.Wrap;
            Res(t, TextBlock.FontFamilyProperty, font);
            if (brush != null) Res(t, TextBlock.ForegroundProperty, brush);
            return t;
        }
        static TextBlock Label(string text, string brush = "InkFaint", double size = 10.5) => Text(Tracked(text), "FMono", size, brush, noWrap: true);

        static Grid NewGrid(params string[] cols)
        {
            var g = new Grid();
            foreach (var c in cols)
                g.ColumnDefinitions.Add(new ColumnDefinition { Width = c == "*" ? new GridLength(1, GridUnitType.Star) : c == "Auto" ? GridLength.Auto : new GridLength(double.Parse(c)) });
            return g;
        }
        static T Add<T>(Panel panel, T child, int col = -1) where T : UIElement
        {
            if (col >= 0) Grid.SetColumn(child, col);
            panel.Children.Add(child);
            return child;
        }
        Button NewButton(string text, Action onClick, bool primary = false, string tip = null)
        {
            var b = new Button { Content = Tracked(text), Style = St(primary ? "RyoPrimary" : "RyoButton"), Margin = new Thickness(8, 0, 0, 0) };
            if (tip != null) b.ToolTip = tip;
            b.Click += (s, e) => { try { onClick(); } catch (Exception ex) { ShowFailure(ex); } };
            return b;
        }
        static Border Sep() { var s = new Border { Height = 1 }; Res(s, Border.BackgroundProperty, "LineSoft"); return s; }
        static Thickness T(double l, double t, double r, double b) => new Thickness(l, t, r, b);

        // ================================================================ state
        void SetDraft(string key, object value)
        {
            if (Syncing) return;
            Draft[key] = value;
            UpdateActionBar();
        }
        List<string> Pending() => Draft.Keys.Where(k => !V.Same(Draft[k], Committed[k])).ToList();

        // =========================================================== the window
        void SetupChrome()
        {
            Res(RailBox, Border.BackgroundProperty, "PaperLift"); Res(RailBox, Border.BorderBrushProperty, "LineSoft");
            Res(ActionBar, Border.BorderBrushProperty, "LineSoft"); Res(ActionBar, Border.BackgroundProperty, "Paper");
            Res(DiffBox, Border.BackgroundProperty, "PaperLift"); Res(DiffBox, Border.BorderBrushProperty, "LineStrong");
            Res(Seal, Border.BackgroundProperty, "Sun"); Res(RootGrid, Panel.BackgroundProperty, "Paper");
            Res(this, BackgroundProperty, "Paper"); Res(this, BorderBrushProperty, "Line"); Res(this, ForegroundProperty, "Ink"); Res(this, FontFamilyProperty, "FUi");
            SealText.Text = "力";
            Res(SealText, TextBlock.FontFamilyProperty, "FJp"); Res(SealText, TextBlock.ForegroundProperty, "Paper");
            Mast1.Text = "RYOKU"; Mast1.FontSize = 14; Mast1.FontWeight = FontWeights.Bold;
            Res(Mast1, TextBlock.FontFamilyProperty, "FMono"); Res(Mast1, TextBlock.ForegroundProperty, "Ink");
            Mast2.Text = "WINDOWS · SETTINGS"; Mast2.FontSize = 10;
            Res(Mast2, TextBlock.FontFamilyProperty, "FMono"); Res(Mast2, TextBlock.ForegroundProperty, "InkFaint");
            Foot.Text = "Ctrl+K - поиск   Ctrl+S - сохранить   Esc - закрыть";
            Res(Foot, TextBlock.FontFamilyProperty, "FMono"); Res(Foot, TextBlock.ForegroundProperty, "InkFaint");
            Res(Status, TextBlock.FontFamilyProperty, "FMono");

            Search.Style = St("RyoText");
            SearchHint.Text = "Поиск настроек…";
            Res(SearchHint, TextBlock.ForegroundProperty, "InkFaint");
            Search.TextChanged += (s, e) =>
            {
                SearchHint.Visibility = Search.Text.Length > 0 ? Visibility.Collapsed : Visibility.Visible;
                if (Syncing) return;
                var q = Search.Text.Trim();
                if (q.Length >= 2) ShowSearch(q); else if (q.Length == 0) ShowPage(Current);
            };

            // window chrome: FILES, LOG, minimise, close
            foreach (var (t, tip, run) in new (string, string, Action)[]
            {
                (Tracked("Files"), "Открыть папку rice", () => Sys.Open("explorer.exe", Q(R.Root))),
                (Tracked("Log"), "Лог последнего применения", () => { var l = R.C("settings-apply.log"); if (File.Exists(l)) Sys.Open("notepad.exe", Q(l)); }),
                ("—", "Свернуть", () => WindowState = WindowState.Minimized),
                ("✕", "Закрыть", () => Close()),
            })
            {
                var b = new Button { Style = St("RyoButton"), Content = t, ToolTip = tip, Padding = T(11, 5, 11, 5), Margin = T(6, 0, 0, 0) };
                Res(b, BorderBrushProperty, "LineSoft");
                WindowChrome.SetIsHitTestVisibleInChrome(b, true);
                b.Click += (s, e) => run();
                Chrome.Children.Add(b);
            }

            // action bar
            BtnDiff = NewButton("Изменения", ShowDiff, tip: "Что будет записано");
            BtnReset = NewButton("По умолчанию", () =>
            {
                var p = Pages[Current];
                foreach (var sec in p.Sections) foreach (var r in sec.Rows) if (r.Key != null && Defaults.Contains(r.Key)) Draft[r.Key] = Defaults[r.Key];
                foreach (var k in p.ResetKeys) if (Defaults.Contains(k)) Draft[k] = Defaults[k];
                ShowPage(Current);
            }, tip: "Заводские значения для этой страницы (ещё не записаны)");
            BtnRevert = NewButton("Отменить", () => { Draft = Committed.Clone(); ShowPage(Current); }, tip: "Вернуть всё как сохранено");
            BtnSave = NewButton("Сохранить", () => SaveDraft(), primary: true, tip: "Ctrl+S");
            foreach (var b in new[] { BtnDiff, BtnReset, BtnRevert, BtnSave }) Actions.Children.Add(b);

            PreviewKeyDown += (s, e) =>
            {
                var ctrl = (Keyboard.Modifiers & ModifierKeys.Control) != 0;
                if (ctrl && (e.Key == Key.K || e.Key == Key.F)) { Search.Focus(); Search.SelectAll(); e.Handled = true; }
                else if (ctrl && e.Key == Key.S) { SaveDraft(); e.Handled = true; }
                else if (e.Key == Key.Escape)
                {
                    if (DiffPopup.IsOpen) DiffPopup.IsOpen = false;
                    else if (Search.Text.Length > 0) Search.Text = "";
                    else Close();
                    e.Handled = true;
                }
            };
            Closing += (s, e) =>
            {
                var n = Pending().Count;
                if (n > 0 && !Busy && Cli.Snapshot == null)
                {
                    var r = MessageBox.Show(this, $"{n} {Sys.Plural(n, "изменение не сохранено", "изменения не сохранены", "изменений не сохранено")}. Закрыть без сохранения?", "Ryoku Settings", MessageBoxButton.YesNo, MessageBoxImage.Question);
                    if (r != MessageBoxResult.Yes) e.Cancel = true;
                }
            };
        }
        static string Q(string s) => "\"" + s + "\"";

        /// Start menu shortcut: the installer makes it too; this also moves old ones (the former settings.ps1) over to the exe
        void EnsureStartMenuShortcut()
        {
            if (Cli.Snapshot != null) return;
            try
            {
                var lnk = System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "Ryoku Settings.lnk");
                var cur = File.Exists(lnk) ? Sys.ReadShortcut(lnk) : ("", "");
                if (!File.Exists(lnk) || !string.Equals(cur.Item1, R.Exe, StringComparison.OrdinalIgnoreCase))
                    Sys.MakeShortcut(lnk, R.Exe, "", R.Root, R.Exe + ",0", "Ryoku Settings (Alt+,)");
            }
            catch { }
        }

        // ================================================================= rail
        void BuildRail()
        {
            Rail.Children.Clear();
            foreach (var g in Groups)
            {
                if (g.Name.Length > 0)
                {
                    var hg = NewGrid("Auto", "*"); hg.Margin = T(10, 18, 4, 6);
                    var num = Text(g.N, "FMono", 10, "Sun", noWrap: true); num.Margin = T(0, 0, 10, 0);
                    Add(hg, num, 0);
                    Add(hg, Label(g.Name, "InkFaint", 10), 1);
                    Rail.Children.Add(hg);
                    var rule = new Border { Height = 1, Margin = T(10, 0, 4, 6) };
                    Res(rule, Border.BackgroundProperty, "LineSoft");
                    Rail.Children.Add(rule);
                }
                else Rail.Children.Add(new Border { Height = 14 });
                foreach (var id in g.Pages)
                {
                    var p = Pages[id];
                    var rb = new RadioButton { Style = St("RyoRail"), GroupName = "rail", Tag = id };
                    var c = NewGrid("22", "*", "Auto");
                    var lead = Text("//", "FMono", 11, null, noWrap: true);
                    lead.VerticalAlignment = VerticalAlignment.Center;
                    lead.SetBinding(VisibilityProperty, new Binding("IsChecked") { Source = rb, Converter = new BooleanToVisibilityConverter() });
                    Add(c, lead, 0);
                    Add(c, Text(p.Title, "FUi", 14, null, "Medium", true), 1);
                    var jp = Text(p.Jp, "FJp", 12, null, noWrap: true); jp.Opacity = 0.55; jp.VerticalAlignment = VerticalAlignment.Center;
                    Add(c, jp, 2);
                    rb.Content = c;
                    rb.Checked += (s, e) =>
                    {
                        if (Syncing) return;
                        if (Search.Text.Length > 0) { Syncing = true; Search.Text = ""; Syncing = false; }
                        ShowPage(id);
                    };
                    RailButtons[id] = rb;
                    Rail.Children.Add(rb);
                }
            }
        }

        // ================================================================ pages
        void ShowPage(string id)
        {
            if (!Pages.ContainsKey(id)) id = "overview";
            Current = id;
            Syncing = true;
            try
            {
                PagePanel.Children.Clear();
                var p = Pages[id];
                PagePanel.Children.Add(PageHead(GroupOf.TryGetValue(id, out var g) && g.Length > 0 ? g : "Ryoku", p.Title, p.Desc));
                switch (p.Custom)
                {
                    case "overview": BuildOverview(PagePanel); break;
                    case "about": BuildAbout(PagePanel); break;
                    case "apps": BuildApps(PagePanel); break;
                    case "wallpapers": BuildWallpapers(PagePanel); break;
                    default: foreach (var sec in p.Sections) PagePanel.Children.Add(NewSection(sec.Title, sec.Rows)); break;
                }
                if (!KeepScroll) Scroll.ScrollToTop();
                KeepScroll = false;
                if (RailButtons.TryGetValue(id, out var rb)) rb.IsChecked = true;
            }
            finally { Syncing = false; }
            UpdateActionBar();
        }

        void ShowSearch(string q)
        {
            Syncing = true;
            try
            {
                PagePanel.Children.Clear();
                PagePanel.Children.Add(PageHead("Поиск", $"«{q}»", null));
                int found = 0;
                foreach (var id in PageOrder)
                {
                    var p = Pages[id];
                    var hits = new List<Row>();
                    foreach (var sec in p.Sections)
                        foreach (var r in sec.Rows)
                        {
                            var hay = $"{p.Title} {sec.Title} {r.Label} {r.Desc}";
                            if (hay.IndexOf(q, StringComparison.CurrentCultureIgnoreCase) >= 0) hits.Add(r);
                        }
                    if (hits.Count > 0) { PagePanel.Children.Add(NewSection($"{p.Title}  {p.Jp}", hits)); found += hits.Count; }
                }
                if (found == 0) { var n = Text("Ничего не нашлось.", "FUi", 14, "InkFaint"); n.Margin = T(2, 30, 0, 0); PagePanel.Children.Add(n); }
                Scroll.ScrollToTop();
            }
            finally { Syncing = false; }
        }

        /// re-render whatever is on screen (a page or the search results)
        void Refresh(bool keepScroll = true)
        {
            KeepScroll = keepScroll;
            if (Search.Text.Trim().Length >= 2) ShowSearch(Search.Text.Trim()); else ShowPage(Current);
        }

        // =========================================================== action bar
        void SetStatus(string text, string brush = "InkFaint")
        {
            Status.Text = Tracked(text);
            Res(Status, TextBlock.ForegroundProperty, brush);
            Res(StatusDot, Shape.FillProperty, brush == "InkFaint" ? "InkFaint" : brush == "Alert" ? "Alert" : "Sun");
        }
        void UpdateActionBar()
        {
            if (Busy || BtnSave == null) return;
            var n = Pending().Count;
            if (n > 0) SetStatus($"{n} {Sys.Plural(n, "изменение", "изменения", "изменений")} не сохранено", "Ink");
            else if (LastError != null) SetStatus(LastError, "Alert");
            else SetStatus("Сохранено · уже на рабочем столе");
            BtnSave.IsEnabled = BtnRevert.IsEnabled = BtnDiff.IsEnabled = n > 0;
            BtnReset.IsEnabled = true;
        }
        void SetBusy(bool on, string what)
        {
            Busy = on;
            foreach (var b in new[] { BtnSave, BtnRevert, BtnReset, BtnDiff }) b.IsEnabled = !on;
            BusyWhat = what;
            if (on) SetStatus($"Применяю · {what}", "Sun"); else UpdateActionBar();
        }
        public void ShowFailure(Exception ex)
        {
            LastError = "Ошибка · " + ex.Message;
            try { File.AppendAllText(R.C("settings-errors.log"), $"[{DateTime.Now:s}] {ex}\r\n\r\n", Json.Utf8NoBom); } catch { }
            if (Busy) SetBusy(false, "");   // never leave the window stuck in "applying"
            SetStatus(LastError, "Alert");
        }

        void ShowDiff()
        {
            DiffList.Children.Clear();
            DiffList.Children.Add(Label("Будет записано", "InkFaint", 10));
            string Fmt(object v) => v is bool b ? (b ? "вкл" : "выкл") : V.Str(v).Length > 24 ? V.Str(v).Substring(0, 22) + "…" : V.Str(v).Length == 0 ? "—" : V.Str(v);
            foreach (var k in Pending())
            {
                var g = NewGrid("*", "Auto"); g.Margin = T(0, 10, 0, 0);
                Add(g, Text(LabelOf.TryGetValue(k, out var l) ? l : k, "FUi", 13, "Ink"), 0);
                var ch = Text($"{Fmt(Committed[k])}  ->  {Fmt(Draft[k])}", "FMono", 11.5, "InkDim", noWrap: true);
                ch.Margin = T(16, 0, 0, 0); ch.VerticalAlignment = VerticalAlignment.Center;
                Add(g, ch, 1);
                DiffList.Children.Add(g);
            }
            DiffPopup.PlacementTarget = BtnDiff;
            DiffPopup.IsOpen = true;
        }

        // ============================================================= snapshot
        /// -Snapshot x.png [-Set k=v,...] [-Save]: render the window to a PNG and close (layout checks)
        void RunSnapshot()
        {
            foreach (var e in Cli.Set)
            {
                var i = e.IndexOf('=');
                if (i < 0) continue;
                var k = e.Substring(0, i); object v = e.Substring(i + 1);
                var cur = Draft[k];
                if (cur is bool) v = new[] { "true", "1", "$true" }.Contains(((string)v).ToLowerInvariant());
                else if (cur is int || cur is double) v = V.Int(v);
                SetDraft(k, v);
            }
            if (Cli.Set.Count > 0) ShowPage(Current);
            if (!string.IsNullOrEmpty(Cli.Search)) Search.Text = Cli.Search;
            var start = DateTime.Now;
            if (Cli.Save) SaveDraft();
            var t = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(700) };
            t.Tick += (s, e) =>
            {
                var age = (DateTime.Now - start).TotalSeconds;
                if ((Job != null || Busy || Scan != null || WpFetching) && age < 90) return;   // wait for SAVE / scans
                if (Current == "wallpapers" && age < 8) return;                                  // thumbnails load from the web
                t.Stop();
                var root = (FrameworkElement)Content;
                var dpi = VisualTreeHelper.GetDpi(this);
                var bmp = new RenderTargetBitmap((int)(root.ActualWidth * dpi.DpiScaleX), (int)(root.ActualHeight * dpi.DpiScaleY), 96 * dpi.DpiScaleX, 96 * dpi.DpiScaleY, PixelFormats.Pbgra32);
                bmp.Render(root);
                var enc = new PngBitmapEncoder();
                enc.Frames.Add(BitmapFrame.Create(bmp));
                using (var fs = File.Create(Cli.Snapshot)) enc.Save(fs);
                Close();
            };
            t.Start();
        }
    }
}
