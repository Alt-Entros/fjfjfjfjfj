using System;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using System.Threading;

namespace Ryoku.Settings
{
    /// what the zapret page shows: modules\zapret\zapret-lib.ps1's read-only helpers in C# (changes still go through zapret.ps1 / install.ps1)
    sealed class ZapretInfo
    {
        const string SvcKey = @"HKLM\SYSTEM\CurrentControlSet\Services\zapret";

        public string Dir = @"C:\zapret";
        public bool Installed;
        public string Status;          // null = no service
        public string Current = "";
        public bool Off;               // turned off: start type Disabled
        public string[] Strategies = new string[0];
        public string Version = "";
        public object State;           // <state>\zapret\state.json
        public bool AutoUpdate, AutoStrategy;
        public bool Busy;

        public static ZapretInfo Read()
        {
            var i = new ZapretInfo();
            var img = V.Str(Reg.Get(SvcKey, "ImagePath"));
            var m = Regex.Match(img, @"^""?([^""]+)\\bin\\winws\.exe", RegexOptions.IgnoreCase);
            if (m.Success) i.Dir = m.Groups[1].Value;
            i.Installed = File.Exists(Path.Combine(i.Dir, "bin", "winws.exe"));
            i.State = Json.ReadFile(R.C("zapret", "state.json"));
            i.Busy = TestBusy();
            if (Reg.Exists(SvcKey))
            {
                i.Status = Sys.ServiceStatus("zapret");
                i.Current = V.Str(Reg.Get(SvcKey, "zapret-discord-youtube"));
                i.Off = V.Int(Reg.Get(SvcKey, "Start")) == 4;
            }
            if (i.Installed) { i.Strategies = FindStrategies(i.Dir); i.Version = LocalVersion(i.Dir); }
            var sch = Json.ReadFile(R.C("zapret", "schedule.json"));
            if (sch != null) { i.AutoUpdate = V.Bool(Json.Get(sch, "update")); i.AutoStrategy = V.Bool(Json.Get(sch, "strategy")); }
            return i;
        }

        public bool Running => Status == "Running";

        /// zapret.ps1 holds this mutex while it updates or tests strategies (also as SYSTEM from the task)
        static bool TestBusy()
        {
            try { if (Mutex.TryOpenExisting(@"Global\RyokuZapret", out var mx)) { mx.Dispose(); return true; } return false; }
            catch (UnauthorizedAccessException) { return true; }
            catch { return false; }
        }

        /// general, general (ALT), general (ALT2) ... general (ALT10): natural order
        static string[] FindStrategies(string dir)
        {
            try
            {
                return Directory.GetFiles(dir, "general*.bat").Select(Path.GetFileNameWithoutExtension)
                    .OrderBy(n => Regex.Replace(n, @"\d+", x => x.Value.PadLeft(8, '0')), StringComparer.OrdinalIgnoreCase).ToArray();
            }
            catch { return new string[0]; }
        }

        static string LocalVersion(string dir)
        {
            try
            {
                foreach (var l in File.ReadLines(Path.Combine(dir, "service.bat")).Take(40))
                {
                    var m = Regex.Match(l, @"LOCAL_VERSION=([^""\s]+)");
                    if (m.Success) return m.Groups[1].Value;
                }
            }
            catch { }
            return "";
        }

        /// -1 / 0 / 1; tags that are not versions: different = newer
        public static int Compare(string a, string b)
        {
            if (System.Version.TryParse(a.TrimStart('v'), out var va) && System.Version.TryParse(b.TrimStart('v'), out var vb)) return va.CompareTo(vb);
            return a == b ? 0 : 1;
        }
    }
}
