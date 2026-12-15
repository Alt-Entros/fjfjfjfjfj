using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Runtime.InteropServices;

namespace Ryoku.Agent
{
    /// The auto-hidden taskbar comes up only when you ask for it: the mouse at the bottom edge or the Win key.
    /// A flashing button (a new message in Discord / Telegram, Steam) brings an auto-hidden taskbar up and keeps it
    /// there until the app is activated - Windows has no switch for that. So the taskbar window is hidden outright
    /// and shown again on demand; while hidden, nothing can pull it up. Only with Windows' own auto-hide on.
    static class Taskbar
    {
        static readonly Dictionary<IntPtr, long> LastWanted = new Dictionary<IntPtr, long>();
        static readonly HashSet<IntPtr> HiddenByUs = new HashSet<IntPtr>();
        static long _winAt;
        const int KeepMs = 1000;   // after the mouse left the taskbar / the shell lost focus

        /// Start menu, search, quick settings, notification center, tray overflow, taskbar menus: keep the taskbar up meanwhile
        static readonly HashSet<string> ShellClasses = new HashSet<string>
        {
            "Shell_TrayWnd", "Shell_SecondaryTrayWnd", "NotifyIconOverflowWindow", "TopLevelWindowForOverflowXamlIsland",
            "XamlExplorerHostIslandWindow", "Windows.UI.Core.CoreWindow", "Xaml_WindowedPopupClass", "ControlCenterWindow", "#32768",
        };

        public static void OnWinKey() => _winAt = Stopwatch.GetTimestamp();

        static double Since(long ts) => (Stopwatch.GetTimestamp() - ts) * 1000.0 / Stopwatch.Frequency;

        static bool AutoHideOn()
        {
            var d = new N.APPBARDATA { cbSize = Marshal.SizeOf(typeof(N.APPBARDATA)) };
            return (N.SHAppBarMessage(4 /* ABM_GETSTATE */, ref d) & 1 /* ABS_AUTOHIDE */) != 0;
        }

        static List<IntPtr> Trays()
        {
            var list = new List<IntPtr>();
            var main = N.FindWindow("Shell_TrayWnd", null);
            if (main != IntPtr.Zero) list.Add(main);
            N.EnumWindows((h, l) => { if (N.ClassOf(h) == "Shell_SecondaryTrayWnd") list.Add(h); return true; }, IntPtr.Zero);
            return list;
        }

        static bool ShellForeground()
        {
            var fg = N.GetForegroundWindow();
            if (fg == IntPtr.Zero) return false;
            return ShellClasses.Contains(N.ClassOf(fg)) || ShellClasses.Contains(N.ClassOf(N.GetAncestor(fg, 3 /* GA_ROOTOWNER */)));
        }

        public static void Tick()
        {
            if (!Config.QuietTaskbar || !AutoHideOn()) { RestoreAll(); return; }
            N.GetCursorPos(out var pt);
            var shell = ShellForeground();
            var winKey = _winAt != 0 && Since(_winAt) < 1500;
            var now = Stopwatch.GetTimestamp();
            foreach (var tray in Trays())
            {
                var mon = N.MonitorRect(N.MonitorFromWindow(tray, 2));
                var visible = N.IsWindowVisible(tray);
                var atEdge = pt.Y >= mon.Bottom - 2 && pt.X >= mon.Left && pt.X < mon.Right;
                N.GetWindowRect(tray, out var r);
                var over = visible && pt.X >= r.Left && pt.X < r.Right && pt.Y >= r.Top && pt.Y < r.Bottom && pt.Y >= mon.Top && pt.Y < mon.Bottom;
                var wanted = atEdge || over || shell || winKey;
                if (wanted) LastWanted[tray] = now;
                if (wanted && !visible)
                {
                    N.ShowWindow(tray, N.SW_SHOWNA);
                    HiddenByUs.Remove(tray);
                }
                else if (!wanted && visible && (!LastWanted.TryGetValue(tray, out var at) || Since(at) > KeepMs))
                {
                    N.ShowWindow(tray, N.SW_HIDE);
                    HiddenByUs.Add(tray);
                }
            }
            HiddenByUs.RemoveWhere(h => !N.IsWindow(h));   // Explorer restarted: new windows
        }

        /// the taskbar back as Windows keeps it (feature off, auto-hide off, the agent exits)
        public static void RestoreAll()
        {
            if (HiddenByUs.Count == 0) return;
            foreach (var h in HiddenByUs.ToList()) if (N.IsWindow(h) && !N.IsWindowVisible(h)) N.ShowWindow(h, N.SW_SHOWNA);
            HiddenByUs.Clear();
        }
    }
}
