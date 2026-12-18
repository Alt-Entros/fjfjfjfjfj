using System;
using System.Collections.Generic;
using System.IO;
using System.Threading;
using System.Windows;

namespace Ryoku.Settings
{
    public sealed class Options
    {
        public string Page = "overview";
        public string Snapshot;                         // internal: render the window to this PNG and close (layout checks)
        public List<string> Set = new List<string>();   // internal, with -Snapshot: "key=value" edits put into the draft
        public bool Save;                               // internal, with -Snapshot: press SAVE and wait before the snapshot
        public string Search;                           // internal, with -Snapshot: type this into the search box

        /// the PowerShell window's parameters: -Page zapret, -Snapshot x.png, -Set a=1,b=2, -Save
        public static Options Parse(string[] args)
        {
            var o = new Options();
            for (int i = 0; i < args.Length; i++)
            {
                var a = args[i].TrimStart('-', '/').ToLowerInvariant();
                string Next() => i + 1 < args.Length ? args[++i] : "";
                switch (a)
                {
                    case "page": o.Page = Next(); break;
                    case "snapshot": o.Snapshot = Path.GetFullPath(Next()); break;
                    case "set": foreach (var e in Next().Split(',')) if (e.Trim().Length > 0) o.Set.Add(e.Trim()); break;
                    case "save": o.Save = true; break;
                    case "search": o.Search = Next(); break;
                    default: if (i == 0 && !args[i].StartsWith("-")) o.Page = args[i]; break;
                }
            }
            return o;
        }
    }

    static class Program
    {
        [STAThread]
        static int Main(string[] args)
        {
            var opt = Options.Parse(args);
            Directory.CreateDirectory(R.State);
            MainWindow.Trace("main");
            // multicore JIT: the methods the last start needed are compiled in the background on the next one
            try { System.Runtime.ProfileOptimization.SetProfileRoot(R.State); System.Runtime.ProfileOptimization.StartProfile("settings-startup.jit"); } catch { }

            // one window only (same name as the PowerShell window used): a second Alt+, brings the first one forward
            Mutex mutex = null;
            if (opt.Snapshot == null)
            {
                mutex = new Mutex(false, @"Local\RyokuSettings");
                bool owned;
                try { owned = mutex.WaitOne(0); } catch (AbandonedMutexException) { owned = true; }
                if (!owned) { Native.BringToFront("Ryoku Settings"); return 0; }
            }

            MainWindow.Preload();   // registry, tasks, autostart, zapret: read while WPF loads
            var app = new Application { ShutdownMode = ShutdownMode.OnMainWindowClose };
            // a mistake in one handler must not take the whole window down
            app.DispatcherUnhandledException += (s, e) =>
            {
                e.Handled = true;
                try { (app.MainWindow as MainWindow)?.ShowFailure(e.Exception.InnerException ?? e.Exception); } catch { }
            };
            var win = new MainWindow(opt);
            app.Run(win);
            try { mutex?.ReleaseMutex(); } catch { }
            return 0;
        }
    }
}
