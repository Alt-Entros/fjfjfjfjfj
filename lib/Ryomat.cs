// ryomat - colour engine of "Ryoku for Windows" (a matugen alternative).
//
//   image -> pixels (several frames for animated GIF) -> OKLab
//         -> k-means quantisation -> seeds scored by share + chroma (Material-style "Score")
//         -> tonal palettes in OKLCH (tone 0..100 = OKLab L) -> Material 3 roles + Ryoku tokens + ANSI 16
//
// Compiled at runtime by ryomat.ps1 via Add-Type (C# 5, .NET Framework 4.x).
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Globalization;
using System.Runtime.InteropServices;

namespace Ryomat
{
    public static class Ok
    {
        static double ToLin(double c) { return c <= 0.04045 ? c / 12.92 : Math.Pow((c + 0.055) / 1.055, 2.4); }
        static double ToGam(double c) { return c <= 0.0031308 ? 12.92 * c : 1.055 * Math.Pow(c, 1.0 / 2.4) - 0.055; }

        // sRGB 0..255 -> OKLab
        public static double[] FromRgb(double r8, double g8, double b8)
        {
            double r = ToLin(r8 / 255.0), g = ToLin(g8 / 255.0), b = ToLin(b8 / 255.0);
            double l = Math.Pow(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b, 1.0 / 3);
            double m = Math.Pow(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b, 1.0 / 3);
            double s = Math.Pow(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b, 1.0 / 3);
            return new double[] {
                0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s };
        }

        // OKLab -> sRGB 0..1 (may be out of gamut)
        public static double[] ToRgb(double L, double a, double b)
        {
            double l = L + 0.3963377774 * a + 0.2158037573 * b;
            double m = L - 0.1055613458 * a - 0.0638541728 * b;
            double s = L - 0.0894841775 * a - 1.2914855480 * b;
            l = l * l * l; m = m * m * m; s = s * s * s;
            return new double[] {
                ToGam( 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
                ToGam(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
                ToGam(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s) };
        }

        static bool InGamut(double[] c)
        {
            const double e = 0.0005;
            return c[0] >= -e && c[0] <= 1 + e && c[1] >= -e && c[1] <= 1 + e && c[2] >= -e && c[2] <= 1 + e;
        }

        // OKLCH -> "#rrggbb", chroma reduced (binary search) until it fits sRGB
        public static string Hex(double L, double C, double hDeg)
        {
            L = Math.Max(0, Math.Min(1, L));
            double h = hDeg * Math.PI / 180;
            double[] c = ToRgb(L, C * Math.Cos(h), C * Math.Sin(h));
            if (!InGamut(c))
            {
                double lo = 0, hi = C;
                for (int i = 0; i < 24; i++)
                {
                    double mid = (lo + hi) / 2;
                    double[] t = ToRgb(L, mid * Math.Cos(h), mid * Math.Sin(h));
                    if (InGamut(t)) { lo = mid; c = t; } else hi = mid;
                }
                if (!InGamut(c)) c = ToRgb(L, 0, 0);
            }
            return string.Format("#{0:x2}{1:x2}{2:x2}", B(c[0]), B(c[1]), B(c[2]));
        }

        static int B(double v) { return (int)Math.Round(Math.Max(0, Math.Min(1, v)) * 255); }

        // "#rrggbb" -> {L, C, h}
        public static double[] Lch(string hex)
        {
            hex = hex.TrimStart('#');
            double[] lab = FromRgb(Convert.ToInt32(hex.Substring(0, 2), 16), Convert.ToInt32(hex.Substring(2, 2), 16), Convert.ToInt32(hex.Substring(4, 2), 16));
            double C = Math.Sqrt(lab[1] * lab[1] + lab[2] * lab[2]);
            double h = Math.Atan2(lab[2], lab[1]) * 180 / Math.PI;
            if (h < 0) h += 360;
            return new double[] { lab[0], C, h };
        }
    }

    public class Seed
    {
        public string Hex; public double L, C, H; public double Share, Score;
    }

    public class TonalPalette
    {
        public double Hue, Chroma;
        public TonalPalette(double hue, double chroma) { Hue = Norm(hue); Chroma = chroma; }
        // Material "tone" is CIELAB L*. Convert L* -> luminance Y -> OKLab L (= cbrt(Y) on the grey axis).
        public string Tone(double t) { return Ok.Hex(ToneToL(t), Chroma, Hue); }
        public static double ToneToL(double t)
        {
            t = Math.Max(0, Math.Min(100, t));
            double y = t > 8 ? Math.Pow((t + 16) / 116.0, 3) : t / 903.2963;
            return Math.Pow(y, 1.0 / 3);
        }
        public static double Norm(double h) { h %= 360; return h < 0 ? h + 360 : h; }
    }

    public class Scheme
    {
        public Dictionary<string, string> Colors = new Dictionary<string, string>();
        public Dictionary<string, TonalPalette> Palettes = new Dictionary<string, TonalPalette>();
        public List<Seed> Seeds = new List<Seed>();
        public string Type, Mode; public bool Monochrome;
    }

    public static class Engine
    {
        // ------------------------------------------------------------ pixels
        public static List<double[]> LoadPixels(string path, int maxSide, int maxFrames)
        {
            var px = new List<double[]>();
            using (var img = Image.FromFile(path))
            {
                int frames = 1;
                FrameDimension dim = null;
                try
                {
                    dim = new FrameDimension(img.FrameDimensionsList[0]);
                    frames = img.GetFrameCount(dim);
                }
                catch { dim = null; }

                var picks = new List<int>();
                int n = Math.Min(maxFrames, Math.Max(1, frames));
                for (int i = 0; i < n; i++) { int f = (int)((long)i * frames / n); if (!picks.Contains(f)) picks.Add(f); }

                double scale = Math.Min(1.0, (double)maxSide / Math.Max(img.Width, img.Height));
                int w = Math.Max(1, (int)(img.Width * scale)), h = Math.Max(1, (int)(img.Height * scale));

                foreach (int f in picks)
                {
                    if (dim != null && frames > 1) img.SelectActiveFrame(dim, f);
                    using (var bmp = new Bitmap(w, h, PixelFormat.Format32bppArgb))
                    {
                        using (var g = Graphics.FromImage(bmp))
                        {
                            g.InterpolationMode = InterpolationMode.HighQualityBilinear;
                            g.DrawImage(img, 0, 0, w, h);
                        }
                        var data = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
                        var buf = new byte[data.Stride * h];
                        Marshal.Copy(data.Scan0, buf, 0, buf.Length);
                        bmp.UnlockBits(data);
                        for (int y = 0; y < h; y++)
                            for (int x = 0; x < w; x++)
                            {
                                int o = y * data.Stride + x * 4;
                                if (buf[o + 3] < 128) continue;
                                px.Add(Ok.FromRgb(buf[o + 2], buf[o + 1], buf[o]));
                            }
                    }
                }
            }
            return px;
        }

        // ------------------------------------------------------------ seeds
        public static List<Seed> Extract(string path, int maxSeeds)
        {
            var px = LoadPixels(path, 112, 4);
            if (px.Count == 0) throw new Exception("image has no opaque pixels");
            int k = 14;
            var cents = KMeans(px, k, 16);

            // hue histogram of colourful pixels -> "excited proportion" around each hue (+-15 deg)
            var hueHist = new double[360];
            double colourful = 0;
            foreach (var p in px)
            {
                double c = Math.Sqrt(p[1] * p[1] + p[2] * p[2]);
                if (c < 0.03 || p[0] < 0.15) continue;
                double h = Math.Atan2(p[2], p[1]) * 180 / Math.PI; if (h < 0) h += 360;
                hueHist[((int)Math.Round(h)) % 360] += 1; colourful += 1;
            }

            var cands = new List<Seed>();
            foreach (var c in cents)
            {
                double L = c[0], C = Math.Sqrt(c[1] * c[1] + c[2] * c[2]);
                double H = Math.Atan2(c[2], c[1]) * 180 / Math.PI; if (H < 0) H += 360;
                if (C < 0.035 || L < 0.12 || L > 0.97) continue;
                double around = 0;
                for (int d = -15; d <= 15; d++) around += hueHist[((int)Math.Round(H) + d + 720) % 360];
                double share = around / px.Count;
                if (share < 0.005) continue;
                // Material Score: proportion matters, chroma matters more above "camChroma 48" (~0.16 here)
                double camC = C * 300;
                double score = share * 100 * 0.7 + (camC - 48) * (camC < 48 ? 0.1 : 0.3);
                var s = new Seed(); s.L = L; s.C = C; s.H = H; s.Share = share; s.Score = score;
                s.Hex = Ok.Hex(L, C, H);
                cands.Add(s);
            }
            cands.Sort(delegate (Seed a, Seed b) { return b.Score.CompareTo(a.Score); });

            var picked = new List<Seed>();
            foreach (int minDist in new int[] { 60, 45, 30, 15 })
            {
                foreach (var s in cands)
                {
                    if (picked.Count >= maxSeeds) break;
                    if (picked.Contains(s)) continue;
                    bool ok = true;
                    foreach (var p in picked) if (HueDist(p.H, s.H) < minDist) { ok = false; break; }
                    if (ok) picked.Add(s);
                }
                if (picked.Count >= maxSeeds) break;
            }
            return picked;   // empty => monochrome image
        }

        static double HueDist(double a, double b) { double d = Math.Abs(a - b) % 360; return d > 180 ? 360 - d : d; }

        static List<double[]> KMeans(List<double[]> px, int k, int iters)
        {
            var rnd = new Random(42);
            var cents = new List<double[]>();
            cents.Add((double[])px[rnd.Next(px.Count)].Clone());
            var dist = new double[px.Count];
            // k-means++ init (deterministic seed)
            while (cents.Count < k)
            {
                double sum = 0;
                for (int i = 0; i < px.Count; i++)
                {
                    double best = double.MaxValue;
                    foreach (var c in cents) best = Math.Min(best, D2(px[i], c));
                    dist[i] = best; sum += best;
                }
                if (sum <= 0) break;
                double r = rnd.NextDouble() * sum;
                int pick = 0;
                for (; pick < px.Count - 1; pick++) { r -= dist[pick]; if (r <= 0) break; }
                cents.Add((double[])px[pick].Clone());
            }
            var assign = new int[px.Count];
            for (int it = 0; it < iters; it++)
            {
                var acc = new double[cents.Count, 4];
                for (int i = 0; i < px.Count; i++)
                {
                    int bi = 0; double bd = double.MaxValue;
                    for (int j = 0; j < cents.Count; j++) { double d = D2(px[i], cents[j]); if (d < bd) { bd = d; bi = j; } }
                    assign[i] = bi;
                    acc[bi, 0] += px[i][0]; acc[bi, 1] += px[i][1]; acc[bi, 2] += px[i][2]; acc[bi, 3] += 1;
                }
                for (int j = 0; j < cents.Count; j++)
                    if (acc[j, 3] > 0) cents[j] = new double[] { acc[j, 0] / acc[j, 3], acc[j, 1] / acc[j, 3], acc[j, 2] / acc[j, 3] };
            }
            return cents;
        }

        static double D2(double[] a, double[] b)
        {
            double x = a[0] - b[0], y = a[1] - b[1], z = a[2] - b[2];
            return x * x + y * y + z * z;
        }

        // ------------------------------------------------------------ scheme
        public static Scheme Build(string seedHex, string type, string mode, bool monochrome)
        {
            var lch = Ok.Lch(seedHex);
            double h = lch[2], c = lch[1];
            var s = new Scheme(); s.Type = type; s.Mode = mode; s.Monochrome = monochrome;
            var P = s.Palettes;

            switch (type)
            {
                case "vivid":
                    P["primary"] = new TonalPalette(h, Math.Max(c, 0.17));
                    P["secondary"] = new TonalPalette(h + 15, 0.09);
                    P["tertiary"] = new TonalPalette(h + 60, 0.11);
                    P["neutral"] = new TonalPalette(h, 0.03);
                    P["neutral_variant"] = new TonalPalette(h, 0.04);
                    break;
                case "fidelity":
                    P["primary"] = new TonalPalette(h, c);
                    P["secondary"] = new TonalPalette(h, Math.Max(c - 0.08, c * 0.5));
                    P["tertiary"] = new TonalPalette(h + 60, c * 0.6);
                    P["neutral"] = new TonalPalette(h, c / 8);
                    P["neutral_variant"] = new TonalPalette(h, c / 8 + 0.01);
                    break;
                case "monochrome":
                    P["primary"] = new TonalPalette(h, 0);
                    P["secondary"] = new TonalPalette(h, 0);
                    P["tertiary"] = new TonalPalette(h, 0);
                    P["neutral"] = new TonalPalette(h, 0);
                    P["neutral_variant"] = new TonalPalette(h, 0);
                    break;
                default: // "tonal-spot" and "ryoku"
                    P["primary"] = new TonalPalette(h, Math.Min(Math.Max(c, 0.10), 0.13));
                    P["secondary"] = new TonalPalette(h, 0.05);
                    P["tertiary"] = new TonalPalette(h + 60, 0.08);
                    P["neutral"] = new TonalPalette(h, monochrome ? 0.006 : 0.016);
                    P["neutral_variant"] = new TonalPalette(h, monochrome ? 0.01 : 0.026);
                    break;
            }
            P["error"] = new TonalPalette(27, 0.19);

            bool dark = mode != "light";
            var C = s.Colors;
            Func<string, double, string> T = delegate (string pal, double tone) { return P[pal].Tone(tone); };

            // Material 3 roles (matugen names, snake_case)
            string[] accents = { "primary", "secondary", "tertiary", "error" };
            foreach (var a in accents)
            {
                C[a] = T(a, dark ? 80 : 40);
                C["on_" + a] = T(a, dark ? 20 : 100);
                C[a + "_container"] = T(a, dark ? 30 : 90);
                C["on_" + a + "_container"] = T(a, dark ? 90 : 10);
                C[a + "_fixed"] = T(a, 90);
                C[a + "_fixed_dim"] = T(a, 80);
                C["on_" + a + "_fixed"] = T(a, 10);
            }
            C["background"] = T("neutral", dark ? 6 : 98);
            C["on_background"] = T("neutral", dark ? 90 : 10);
            C["surface"] = T("neutral", dark ? 6 : 98);
            C["surface_dim"] = T("neutral", dark ? 6 : 87);
            C["surface_bright"] = T("neutral", dark ? 24 : 98);
            C["surface_container_lowest"] = T("neutral", dark ? 4 : 100);
            C["surface_container_low"] = T("neutral", dark ? 10 : 96);
            C["surface_container"] = T("neutral", dark ? 12 : 94);
            C["surface_container_high"] = T("neutral", dark ? 17 : 92);
            C["surface_container_highest"] = T("neutral", dark ? 22 : 90);
            C["surface_variant"] = T("neutral_variant", dark ? 30 : 90);
            C["on_surface"] = T("neutral", dark ? 90 : 10);
            C["on_surface_variant"] = T("neutral_variant", dark ? 80 : 30);
            C["outline"] = T("neutral_variant", dark ? 60 : 50);
            C["outline_variant"] = T("neutral_variant", dark ? 30 : 80);
            C["inverse_surface"] = T("neutral", dark ? 90 : 20);
            C["inverse_on_surface"] = T("neutral", dark ? 20 : 95);
            C["inverse_primary"] = T("primary", dark ? 40 : 80);
            C["surface_tint"] = C["primary"];
            C["shadow"] = "#000000";
            C["scrim"] = "#000000";
            C["source_color"] = seedHex.ToLowerInvariant();

            // Ryoku tokens (paper & ink, one "sun"). For "ryoku" the sun is vivid, else it is primary.
            double sunC = monochrome ? 0.20 : Math.Max(c, 0.16);
            double sunH = monochrome ? 29 : h;
            string sun = type == "ryoku" ? Ok.Hex(dark ? 0.64 : 0.55, sunC, sunH) : (type == "monochrome" ? T("primary", dark ? 85 : 30) : C["primary"]);
            C["sun"] = sun;
            C["alert"] = "#e2342a";
            if (dark)
            {
                C["paper"] = T("neutral", type == "ryoku" ? 0.6 : 6);
                C["paper_lift"] = T("neutral", type == "ryoku" ? 3 : 10);
                C["keycap"] = T("neutral", type == "ryoku" ? 8 : 14);
                C["inactive_border"] = T("neutral", type == "ryoku" ? 10 : 18);
                C["ink"] = T("neutral_variant", 84);
                C["ink_dim"] = T("neutral_variant", 73);
                C["ink_muted"] = T("neutral_variant", 63);
                C["ink_faint"] = T("neutral_variant", 52);
            }
            else
            {
                C["paper"] = T("neutral", 97);
                C["paper_lift"] = T("neutral", 94);
                C["keycap"] = T("neutral", 90);
                C["inactive_border"] = T("neutral", 86);
                C["ink"] = T("neutral_variant", 18);
                C["ink_dim"] = T("neutral_variant", 30);
                C["ink_muted"] = T("neutral_variant", 42);
                C["ink_faint"] = T("neutral_variant", 54);
            }

            // ANSI 16, harmonised toward the seed hue (max 15 deg), like Material "blend"
            string[] names = { "red", "green", "yellow", "blue", "magenta", "cyan" };
            double[] hues = { 27, 145, 90, 255, 330, 200 };
            for (int i = 0; i < names.Length; i++)
            {
                double hh = monochrome ? hues[i] : Harmonize(hues[i], h);
                double cc = type == "monochrome" ? 0.02 : 0.12;
                C["term_" + names[i]] = Ok.Hex(dark ? 0.70 : 0.50, cc, hh);
                C["term_bright_" + names[i]] = Ok.Hex(dark ? 0.80 : 0.42, cc * 0.9, hh);
            }
            C["term_black"] = C["keycap"];
            C["term_bright_black"] = C["ink_faint"];
            C["term_white"] = C["ink_dim"];
            C["term_bright_white"] = C["ink"];

            // Windows accent ramp (AccentPalette: light3..dark3)
            double[] ramp = { 0.30, 0.20, 0.10, 0, -0.08, -0.16, -0.24 };
            string[] rn = { "accent_light3", "accent_light2", "accent_light1", "accent", "accent_dark1", "accent_dark2", "accent_dark3" };
            var sl = Ok.Lch(sun);
            for (int i = 0; i < ramp.Length; i++) C[rn[i]] = Ok.Hex(sl[0] + ramp[i], sl[1], sl[2]);
            return s;
        }

        static double Harmonize(double hue, double toward)
        {
            double d = toward - hue; d = ((d + 540) % 360) - 180;
            double rot = Math.Min(Math.Abs(d) * 0.5, 15) * Math.Sign(d);
            return TonalPalette.Norm(hue + rot);
        }
    }
}
