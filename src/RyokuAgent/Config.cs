using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using Ryoku.Settings;

namespace Ryoku.Agent
{
    /// what the agent does, from settings.json (Ryoku Settings writes it) and the game lists; re-read when the files change
    static class Config
    {
        public static volatile bool DoubleSpace = true, QuietTaskbar = true;
        public static volatile HashSet<string> Exclude = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        public static volatile HashSet<string> Games = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        static string _stamp = "";

        static string[] Files => new[] { R.P("settings.json"), R.P("lib", "settings-defaults.json"), R.P("games.txt"), R.C("games.detected.txt") };

        public static bool ReloadIfChanged()
        {
            var stamp = string.Join("|", Files.Select(f => { try { return File.Exists(f) ? File.GetLastWriteTimeUtc(f).Ticks.ToString() : "-"; } catch { return "?"; } }));
            if (stamp == _stamp) return false;
            try
            {
                var s = Store.Load();
                DoubleSpace = V.Bool(s["agent.doubleSpace"] ?? true);
                QuietTaskbar = V.Bool(s["agent.quietTaskbar"] ?? true);
                Exclude = Names(Regex.Split(V.Str(s["agent.doubleSpaceExclude"]), "\r?\n"));
                var games = new List<string>();
                if (File.Exists(R.P("games.txt")))
                    games.AddRange(File.ReadAllLines(R.P("games.txt"), Encoding.UTF8).Where(l => !l.TrimStart().StartsWith("!")));
                if (File.Exists(R.C("games.detected.txt")))
                    games.AddRange(File.ReadAllLines(R.C("games.detected.txt"), Encoding.UTF8).Where(l => l.StartsWith("p:")).Select(l => l.Substring(2)));
                Games = Names(games);
                _stamp = stamp;
                Log.Write($"config: doubleSpace={DoubleSpace} quietTaskbar={QuietTaskbar} exclude={Exclude.Count} games={Games.Count}");
                return true;
            }
            catch (Exception ex) { Log.Write("config: " + ex.Message); return false; }
        }

        /// one process name per line, ".exe" optional, "#" comments
        static HashSet<string> Names(IEnumerable<string> lines) => new HashSet<string>(
            lines.Select(l => Regex.Replace(Regex.Replace(l, "#.*$", "").Trim(), @"\.exe$", "", RegexOptions.IgnoreCase)).Where(l => l.Length > 0),
            StringComparer.OrdinalIgnoreCase);
    }

    static class Log
    {
        static readonly object Gate = new object();
        public static void Write(string line)
        {
            try
            {
                lock (Gate)
                {
                    var f = R.C("agent.log");
                    if (File.Exists(f) && new FileInfo(f).Length > 256 * 1024) File.Delete(f);
                    File.AppendAllText(f, $"{DateTime.Now:yyyy-MM-dd HH:mm:ss}  {line}\r\n");
                }
            }
            catch { }
        }
    }
}
