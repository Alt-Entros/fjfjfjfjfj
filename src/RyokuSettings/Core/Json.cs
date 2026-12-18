using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Web.Script.Serialization;

namespace Ryoku.Settings
{
    /// JSON without extra DLLs: JavaScriptSerializer (in .NET Framework) to read, a small writer to write.
    /// Objects come back as Dictionary&lt;string, object&gt;, arrays as object[].
    static class Json
    {
        public static readonly UTF8Encoding Utf8NoBom = new UTF8Encoding(false);
        public static readonly UTF8Encoding Utf8Bom = new UTF8Encoding(true);

        public static object Parse(string text)
        {
            var js = new JavaScriptSerializer { MaxJsonLength = int.MaxValue, RecursionLimit = 512 };
            return js.DeserializeObject(text);
        }

        public static object ReadFile(string path)
        {
            if (!File.Exists(path)) return null;
            for (int i = 0; i < 3; i++)
            {
                try
                {
                    var t = File.ReadAllText(path, Encoding.UTF8);
                    if (string.IsNullOrWhiteSpace(t)) return null;
                    return Parse(t);
                }
                catch (IOException) when (i < 2) { System.Threading.Thread.Sleep(30); }
                catch { return null; }
            }
            return null;
        }

        public static Dictionary<string, object> Obj(object o) => o as Dictionary<string, object>;

        /// value at a path of keys, or null
        public static object Get(object o, params string[] path)
        {
            foreach (var k in path)
            {
                if (!(o is Dictionary<string, object> d) || !d.TryGetValue(k, out o)) return null;
            }
            return o;
        }
        public static string Str(object o, params string[] path) => V.Str(Get(o, path));
        public static IEnumerable<object> Arr(object o, params string[] path)
        {
            var a = Get(o, path);
            if (a is object[] arr) return arr;
            if (a is ArrayList al) return al.ToArray();
            return new object[0];
        }

        public static string Write(object o) { var sb = new StringBuilder(); WriteValue(sb, o, 0); return sb.ToString(); }

        public static void WriteTextAtomic(string path, string text, Encoding enc = null)
        {
            var e = enc ?? Utf8NoBom;
            var tmp = path + ".tmp";
            File.WriteAllText(tmp, text, e);
            try
            {
                if (File.Exists(path)) File.Replace(tmp, path, null);
                else File.Move(tmp, path);
            }
            catch
            {
                File.WriteAllText(path, text, e);
                try { File.Delete(tmp); } catch { }
            }
        }

        public static void WriteFile(string path, object o) => WriteTextAtomic(path, Write(o), Utf8NoBom);

        static void WriteValue(StringBuilder sb, object o, int depth)
        {
            switch (o)
            {
                case null: sb.Append("null"); return;
                case string s: Quote(sb, s); return;
                case bool b: sb.Append(b ? "true" : "false"); return;
                case int _: case long _: case short _: case byte _: case uint _:
                    sb.Append(Convert.ToString(o, CultureInfo.InvariantCulture)); return;
                case double d: sb.Append(d.ToString("R", CultureInfo.InvariantCulture)); return;
                case float f: sb.Append(f.ToString("R", CultureInfo.InvariantCulture)); return;
                case decimal m: sb.Append(m.ToString(CultureInfo.InvariantCulture)); return;
                case IDictionary<string, object> dict:
                    {
                        if (dict.Count == 0) { sb.Append("{}"); return; }
                        sb.Append("{\n");
                        int i = 0;
                        foreach (var kv in dict)
                        {
                            Indent(sb, depth + 1);
                            Quote(sb, kv.Key); sb.Append(": ");
                            WriteValue(sb, kv.Value, depth + 1);
                            if (++i < dict.Count) sb.Append(',');
                            sb.Append('\n');
                        }
                        Indent(sb, depth); sb.Append('}');
                        return;
                    }
                case IEnumerable e:
                    {
                        var items = new List<object>();
                        foreach (var x in e) items.Add(x);
                        if (items.Count == 0) { sb.Append("[]"); return; }
                        sb.Append("[\n");
                        for (int i = 0; i < items.Count; i++)
                        {
                            Indent(sb, depth + 1);
                            WriteValue(sb, items[i], depth + 1);
                            if (i < items.Count - 1) sb.Append(',');
                            sb.Append('\n');
                        }
                        Indent(sb, depth); sb.Append(']');
                        return;
                    }
                default: Quote(sb, Convert.ToString(o, CultureInfo.InvariantCulture)); return;
            }
        }

        static void Indent(StringBuilder sb, int depth) => sb.Append(' ', depth * 2);

        static void Quote(StringBuilder sb, string s)
        {
            sb.Append('"');
            foreach (var c in s)
            {
                switch (c)
                {
                    case '"': sb.Append("\\\""); break;
                    case '\\': sb.Append("\\\\"); break;
                    case '\n': sb.Append("\\n"); break;
                    case '\r': sb.Append("\\r"); break;
                    case '\t': sb.Append("\\t"); break;
                    default:
                        if (c < 0x20) sb.Append("\\u").Append(((int)c).ToString("x4"));
                        else sb.Append(c);
                        break;
                }
            }
            sb.Append('"');
        }
    }

    /// loose value helpers: the window's state mixes bools, ints and strings like the PowerShell version did
    static class V
    {
        public static string Str(object o)
        {
            switch (o)
            {
                case null: return "";
                case string s: return s;
                case bool b: return b ? "True" : "False";
                case double d: return d.ToString("R", CultureInfo.InvariantCulture);
                case decimal m: return m.ToString(CultureInfo.InvariantCulture);
                default: return Convert.ToString(o, CultureInfo.InvariantCulture);
            }
        }

        public static bool Bool(object o)
        {
            switch (o)
            {
                case null: return false;
                case bool b: return b;
                case string s: return s.Length > 0 && !s.Equals("false", StringComparison.OrdinalIgnoreCase) && s != "0";
                default: return TryNum(o, out var d) && d != 0;
            }
        }

        public static bool TryNum(object o, out double d)
        {
            switch (o)
            {
                case int i: d = i; return true;
                case long l: d = l; return true;
                case double x: d = x; return true;
                case decimal m: d = (double)m; return true;
                case float f: d = f; return true;
                case string s: return double.TryParse(s, NumberStyles.Float, CultureInfo.InvariantCulture, out d);
                default: d = 0; return false;
            }
        }

        public static int Int(object o, int fallback = 0) => TryNum(o, out var d) ? (int)Math.Round(d) : fallback;

        /// numbers from JSON: whole ones become int, the rest double
        public static object Norm(object o)
        {
            if (o is bool || o is string || o == null) return o;
            if (TryNum(o, out var d)) return d == Math.Round(d) && Math.Abs(d) < int.MaxValue ? (object)(int)d : d;
            return o;
        }

        /// the PowerShell window's Test-Same: bools as bools, numbers as numbers, else strings
        public static bool Same(object a, object b)
        {
            if (a is bool || b is bool) return Bool(a) == Bool(b);
            if (TryNum(a, out var da) && TryNum(b, out var db)) return da == db;
            return Str(a) == Str(b);
        }
    }
}
