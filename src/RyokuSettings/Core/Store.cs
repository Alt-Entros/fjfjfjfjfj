using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Linq;

namespace Ryoku.Settings
{
    /// where the rice lives: the folder of the exe (or, while developing, the first parent with lib\settings-defaults.json);
    /// where this PC's state lives (logs, palette, VPN/zapret state): %RYOKU_STATE%, else %LOCALAPPDATA%\Ryoku (as lib\state.ps1)
    static class R
    {
        public static readonly string Root = FindRoot();
        public static readonly string State = FindState();
        public static readonly string Exe = System.Reflection.Assembly.GetExecutingAssembly().Location;
        public static string P(params string[] parts) => Path.Combine(new[] { Root }.Concat(parts).ToArray());
        /// a file in the state folder
        public static string C(params string[] parts) => Path.Combine(new[] { State }.Concat(parts).ToArray());
        /// a file of an optional module: modules\<name>\...
        public static string M(params string[] parts) => Path.Combine(new[] { Root, "modules" }.Concat(parts).ToArray());

        static string FindState()
        {
            var d = Environment.GetEnvironmentVariable("RYOKU_STATE");
            if (string.IsNullOrEmpty(d)) d = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Ryoku");
            try { Directory.CreateDirectory(d); } catch { }
            // the PowerShell scripts started from here use the same folder
            Environment.SetEnvironmentVariable("RYOKU_STATE", d);
            return d;
        }

        static string FindRoot()
        {
            var d = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
            for (var x = d; !string.IsNullOrEmpty(x); x = Path.GetDirectoryName(x))
                if (File.Exists(Path.Combine(x, "lib", "settings-defaults.json"))) return x;
            return d;
        }
    }

    /// an ordered string -> value map: the window's flat state ('wm.gapInner' = 12, 'bar.clock24' = true, ...)
    sealed class Bag : IEnumerable<KeyValuePair<string, object>>
    {
        readonly List<string> _keys = new List<string>();
        readonly Dictionary<string, object> _map = new Dictionary<string, object>();

        public object this[string key]
        {
            get => _map.TryGetValue(key, out var v) ? v : null;
            set { if (!_map.ContainsKey(key)) _keys.Add(key); _map[key] = value; }
        }
        public bool Contains(string key) => _map.ContainsKey(key);
        public void Remove(string key) { if (_map.Remove(key)) _keys.Remove(key); }
        public IReadOnlyList<string> Keys => _keys;
        public int Count => _keys.Count;
        public Bag Clone() { var b = new Bag(); foreach (var k in _keys) b[k] = _map[k]; return b; }
        public IEnumerator<KeyValuePair<string, object>> GetEnumerator() { foreach (var k in _keys) yield return new KeyValuePair<string, object>(k, _map[k]); }
        IEnumerator IEnumerable.GetEnumerator() => GetEnumerator();
    }

    /// lib\settings-store.ps1 in C#: lib\settings-defaults.json (factory) + settings.json (only what differs).
    /// ryomat.ps1 keeps reading these through the PowerShell version, so both stay in the same format.
    static class Store
    {
        static string DefaultsPath => R.P("lib", "settings-defaults.json");
        static string UserPath => R.P("settings.json");

        static void Flatten(object o, string prefix, Bag into)
        {
            if (!(o is Dictionary<string, object> d)) return;
            foreach (var kv in d)
            {
                if (kv.Key.StartsWith("$")) continue;
                var k = prefix.Length > 0 ? prefix + "." + kv.Key : kv.Key;
                if (kv.Value is Dictionary<string, object>) Flatten(kv.Value, k, into);
                else into[k] = V.Norm(kv.Value);
            }
        }

        public static Bag Defaults() { var b = new Bag(); Flatten(Json.ReadFile(DefaultsPath), "", b); return b; }

        /// defaults overlaid with settings.json; unknown keys are ignored, types follow the defaults
        public static Bag Load()
        {
            var flat = Defaults();
            var user = new Bag();
            Flatten(Json.ReadFile(UserPath), "", user);
            foreach (var k in flat.Keys.ToList())
            {
                if (!user.Contains(k)) continue;
                var d = flat[k]; var v = user[k];
                try
                {
                    if (d is bool) flat[k] = V.Bool(v);
                    else if (d is int || d is double) { if (V.TryNum(v, out var n)) flat[k] = V.Norm(n); }
                    else flat[k] = V.Str(v);
                }
                catch { }
            }
            return flat;
        }

        /// writes only the values that differ from the defaults, nested again
        public static void Save(Bag flat)
        {
            var defaults = Defaults();
            var root = new Dictionary<string, object>();
            foreach (var kv in flat)
            {
                if (!defaults.Contains(kv.Key)) continue;
                if (V.Str(defaults[kv.Key]) == V.Str(kv.Value)) continue;
                var parts = kv.Key.Split('.');
                var node = root;
                for (int i = 0; i < parts.Length - 1; i++)
                {
                    if (!(node.TryGetValue(parts[i], out var sub) && sub is Dictionary<string, object> sd)) { sd = new Dictionary<string, object>(); node[parts[i]] = sd; }
                    node = sd;
                }
                node[parts[parts.Length - 1]] = kv.Value;
            }
            Json.WriteTextAtomic(UserPath, root.Count > 0 ? Json.Write(root) : "{}", Json.Utf8NoBom);
        }
    }
}
