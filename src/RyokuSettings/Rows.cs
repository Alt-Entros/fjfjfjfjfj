using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;

namespace Ryoku.Settings
{
    partial class MainWindow
    {
        Grid RowShell(string label, string desc, UIElement control)
        {
            var g = NewGrid("*", "Auto"); g.Margin = T(18, 14, 18, 14);
            var left = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Margin = T(0, 0, 24, 0) };
            left.Children.Add(Text(label, "FUi", 15, "Ink", "Medium"));
            if (!string.IsNullOrEmpty(desc)) { var d = Text(desc, "FUi", 12.5, "InkFaint"); d.Margin = T(0, 3, 0, 0); left.Children.Add(d); }
            Add(g, left, 0);
            if (control is FrameworkElement fe) { fe.VerticalAlignment = VerticalAlignment.Center; Add(g, fe, 1); }
            return g;
        }

        ToggleButton NewSwitch(string key)
        {
            var t = new ToggleButton { Style = St("RyoSwitch"), IsChecked = V.Bool(Draft[key]) };
            t.Checked += (s, e) => SetDraft(key, true);
            t.Unchecked += (s, e) => SetDraft(key, false);
            return t;
        }

        StackPanel NewSlider(Row row)
        {
            var sp = new StackPanel { Orientation = Orientation.Horizontal };
            var s = new Slider
            {
                Style = St("RyoSlider"), Width = 240, Minimum = row.Min, Maximum = row.Max,
                SmallChange = 1, LargeChange = 1, IsSnapToTickEnabled = true, TickFrequency = 1, Value = V.Int(Draft[row.Key])
            };
            var read = Text($"{(int)s.Value} {row.Unit}", "FMono", 12, "InkDim", noWrap: true);
            read.Width = 64; read.TextAlignment = TextAlignment.Right; read.VerticalAlignment = VerticalAlignment.Center;
            s.ValueChanged += (o, e) =>
            {
                var v = (int)Math.Round(s.Value);
                read.Text = $"{v} {row.Unit}";
                SetDraft(row.Key, v);
            };
            sp.Children.Add(s); sp.Children.Add(read);
            return sp;
        }

        Border NewSeg(Row row)
        {
            var box = new Border { CornerRadius = new CornerRadius(6), BorderThickness = new Thickness(1), Padding = new Thickness(2) };
            Res(box, Border.BorderBrushProperty, "LineSoft");
            var sp = new StackPanel { Orientation = Orientation.Horizontal };
            var group = $"seg-{row.Key}-{Guid.NewGuid():N}";
            foreach (var o in row.Options())
            {
                var rb = new RadioButton { Style = St("RyoSeg"), GroupName = group, Content = o.T, IsChecked = V.Str(Draft[row.Key]) == o.V };
                var val = o.V;
                rb.Checked += (s, e) => SetDraft(row.Key, Defaults[row.Key] is int ? (object)V.Int(val) : val);
                sp.Children.Add(rb);
            }
            box.Child = sp;
            return box;
        }

        ComboBox NewCombo(Row row)
        {
            var cb = new ComboBox { Style = St("RyoCombo"), Width = 280 };
            var cur = V.Str(Draft[row.Key]);
            var list = (row.Items?.Invoke() ?? new string[0]).ToList();
            if (cur.Length > 0 && !list.Contains(cur)) list.Insert(0, cur);
            foreach (var i in list) cb.Items.Add(i);
            if (cur.Length > 0) cb.SelectedItem = cur;
            if (list.Count == 0) { cb.IsEnabled = false; cb.Items.Add("-"); cb.SelectedIndex = 0; }
            cb.SelectionChanged += (s, e) => { if (cb.SelectedItem is string v && v != "-") SetDraft(row.Key, v); };
            return cb;
        }

        TextBox NewTextArea(Row row)
        {
            var tb = new TextBox
            {
                Style = St("RyoText"), AcceptsReturn = true, TextWrapping = TextWrapping.NoWrap,
                Height = row.Height > 0 ? row.Height : 300, VerticalScrollBarVisibility = ScrollBarVisibility.Auto, FontSize = 12.5, Text = V.Str(Draft[row.Key])
            };
            Res(tb, Control.FontFamilyProperty, "FMono");
            tb.TextChanged += (s, e) => SetDraft(row.Key, tb.Text);
            return tb;
        }

        UIElement NewRow(Row row)
        {
            switch (row.Type)
            {
                case "switch": return RowShell(row.Label, row.Desc, NewSwitch(row.Key));
                case "slider": return RowShell(row.Label, row.Desc, NewSlider(row));
                case "seg": return RowShell(row.Label, row.Desc, NewSeg(row));
                case "combo": return RowShell(row.Label, row.Desc, NewCombo(row));
                case "text":
                    {
                        var sp = new StackPanel { Margin = T(18, 14, 18, 16) };
                        sp.Children.Add(Text(row.Label, "FMono", 12, "InkDim", noWrap: true));
                        if (!string.IsNullOrEmpty(row.Desc)) { var d = Text(row.Desc, "FUi", 12.5, "InkFaint"); d.Margin = T(0, 3, 0, 10); sp.Children.Add(d); }
                        sp.Children.Add(NewTextArea(row));
                        return sp;
                    }
                case "action":
                    {
                        var bar = new StackPanel { Orientation = Orientation.Horizontal };
                        foreach (var b in row.Buttons) bar.Children.Add(NewButton(b.T, b.Run));
                        return RowShell(row.Label, row.Desc, bar);
                    }
                case "custom": return BuildCustom(row.Build);
            }
            return null;
        }

        UIElement BuildCustom(string name)
        {
            switch (name)
            {
                case "source": return BuildSource();
                case "swatches": return BuildSwatches();
                case "screens": return BuildScreens();
                case "openwindows": return BuildOpenWindows();
                case "zapret": return BuildZapret();
                case "zapretTune": return BuildZapretTune();
                case "zapretVersion": return BuildZapretVersion();
                case "startupApps": return BuildStartupApps();
                case "vpn": return BuildVpn();
                case "games": return BuildGames();
                case "windhawk": return BuildWindhawk();
            }
            return null;
        }

        /// a section: tracked header + a hairline card of rows
        StackPanel NewSection(string title, IEnumerable<Row> rows)
        {
            var wrap = new StackPanel();
            var head = Label(title, "InkFaint", 10.5); head.Margin = T(2, 30, 0, 10);
            wrap.Children.Add(head);
            var card = new Border { CornerRadius = new CornerRadius(6), BorderThickness = new Thickness(1) };
            Res(card, Border.BorderBrushProperty, "Line");
            var inner = new StackPanel();
            int i = 0;
            foreach (var r in rows)
            {
                UIElement el;
                try { el = NewRow(r); } catch (Exception ex) { ShowFailure(ex); el = null; }
                if (el == null) continue;
                if (i++ > 0) inner.Children.Add(Sep());
                inner.Children.Add(el);
            }
            card.Child = inner;
            wrap.Children.Add(card);
            return wrap;
        }

        StackPanel PageHead(string eyebrow, string title, string desc)
        {
            var sp = new StackPanel { Margin = T(0, 6, 0, 0) };
            var eb = new StackPanel { Orientation = Orientation.Horizontal };
            var seal = Text("力", "FJp", 13, "Sun", "Bold", true); seal.Margin = T(0, 0, 10, 0);
            eb.Children.Add(seal);
            var lab = Label(eyebrow, "InkFaint", 10.5); lab.VerticalAlignment = VerticalAlignment.Center;
            eb.Children.Add(lab);
            sp.Children.Add(eb);
            var t = Text(title, "FDisplay", 34, "Ink"); t.Margin = T(0, 10, 0, 0);
            sp.Children.Add(t);
            if (!string.IsNullOrEmpty(desc)) { var d = Text(desc, "FUi", 14, "InkDim"); d.Margin = T(0, 8, 0, 0); d.MaxWidth = 760; d.HorizontalAlignment = HorizontalAlignment.Left; sp.Children.Add(d); }
            return sp;
        }

        static Border Card(UIElement child, Thickness? padding = null)
        {
            var card = new Border { CornerRadius = new CornerRadius(6), BorderThickness = new Thickness(1), Padding = padding ?? T(18, 16, 18, 16), Child = child };
            Res(card, Border.BorderBrushProperty, "Line");
            return card;
        }
        static Ellipse Dot(string brush)
        {
            var e = new Ellipse { Width = 8, Height = 8, Margin = T(0, 0, 12, 0), VerticalAlignment = VerticalAlignment.Center };
            Res(e, Shape.FillProperty, brush);
            return e;
        }
        Grid StatusRow(string name, bool ok, string state, IEnumerable<UIElement> buttons)
        {
            var g = NewGrid("Auto", "*", "Auto", "Auto"); g.Margin = T(18, 12, 18, 12);
            Add(g, Dot(ok ? "Ink" : "InkFaint"), 0);
            Add(g, Text(name, "FUi", 15, "Ink", "Medium", true), 1);
            var st = Text(state, "FMono", 11.5, ok ? "InkDim" : "InkFaint", noWrap: true);
            st.VerticalAlignment = VerticalAlignment.Center; st.Margin = T(0, 0, 8, 0);
            Add(g, st, 2);
            if (buttons != null)
            {
                var bp = new StackPanel { Orientation = Orientation.Horizontal };
                foreach (var b in buttons) bp.Children.Add(b);
                Add(g, bp, 3);
            }
            return g;
        }
        static Border RowsCard(IEnumerable<UIElement> rows)
        {
            var inner = new StackPanel();
            int i = 0;
            foreach (var r in rows) { if (i++ > 0) inner.Children.Add(Sep()); inner.Children.Add(r); }
            return Card(inner, new Thickness(0));
        }
        /// several rows inside one custom block, with hairlines between them
        static StackPanel Rows(IEnumerable<UIElement> rows)
        {
            var sp = new StackPanel();
            int i = 0;
            foreach (var r in rows) { if (i++ > 0) sp.Children.Add(Sep()); sp.Children.Add(r); }
            return sp;
        }
        static TextBlock Heading(string text) { var h = Label(text, "InkFaint", 10.5); h.Margin = T(2, 30, 0, 10); return h; }

        static WrapPanel Swatches(IEnumerable<string> roles, object colors, int size = 40)
        {
            var wp = new WrapPanel();
            foreach (var r in roles)
            {
                var hex = Json.Str(colors, r);
                if (hex.Length == 0) continue;
                var cell = new StackPanel { Margin = T(0, 0, 12, 12) };
                var sw = new Border { Width = size, Height = size, CornerRadius = new CornerRadius(4), BorderThickness = new Thickness(1), Background = new SolidColorBrush(ToColor(hex)), ToolTip = $"{r}  {hex}" };
                Res(sw, Border.BorderBrushProperty, "LineSoft");
                cell.Children.Add(sw);
                var lab = Text(r.StartsWith("term_") ? r.Substring(5).Replace('_', ' ') : r.Replace('_', ' '), "FMono", 9, "InkFaint", noWrap: true);
                lab.Margin = T(0, 5, 0, 0); lab.MaxWidth = size + 20;
                cell.Children.Add(lab);
                wp.Children.Add(cell);
            }
            return wp;
        }

        /// the wallpaper preview: decoded on a worker thread (a 4K jpeg takes ~100 ms), shown when ready
        static readonly Dictionary<string, BitmapSource> ThumbCache = new Dictionary<string, BitmapSource>();
        static Border Thumb(string path, int w = 220)
        {
            if (string.IsNullOrEmpty(path) || !File.Exists(path)) return null;
            var img = new Image { Width = w, Stretch = Stretch.UniformToFill, Height = Math.Round(w * 0.5625) };
            var b = new Border { CornerRadius = new CornerRadius(4), ClipToBounds = true, BorderThickness = new Thickness(1), Child = img };
            Res(b, Border.BorderBrushProperty, "LineSoft");
            Res(b, Border.BackgroundProperty, "Keycap");
            var key = $"{path}|{w}|{File.GetLastWriteTimeUtc(path).Ticks}";
            lock (ThumbCache) { if (ThumbCache.TryGetValue(key, out var hit)) { img.Source = hit; return b; } }
            System.Threading.Tasks.Task.Run(() =>
            {
                try
                {
                    var bi = new BitmapImage();
                    bi.BeginInit(); bi.UriSource = new Uri(path); bi.DecodePixelWidth = w * 2; bi.CacheOption = BitmapCacheOption.OnLoad; bi.EndInit();
                    bi.Freeze();
                    lock (ThumbCache) ThumbCache[key] = bi;
                    img.Dispatcher.BeginInvoke(new Action(() => img.Source = bi));
                }
                catch { }
            });
            return b;
        }
    }
}
