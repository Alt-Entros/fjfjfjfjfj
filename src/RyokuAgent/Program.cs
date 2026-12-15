using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

namespace Ryoku.Agent
{
    /// Ryoku Agent: one background process (task "Ryoku Agent", at logon, no admin rights).
    ///   double space -> ". "          (agent.doubleSpace, agent.doubleSpaceExclude)
    ///   quiet taskbar                 (agent.quietTaskbar)
    /// Settings are re-read when settings.json changes, so Ryoku Settings switches them live.
    /// Stop it with the event Local\RyokuAgentQuit (lib\autostart.ps1 Stop-RyokuAgent): it puts the taskbar back first.
    static class Program
    {
        static IntPtr _hook;
        static N.HookProc _proc;   // keep the delegate alive while the hook is installed

        [STAThread]
        static int Main(string[] args)
        {
            using (var mutex = new Mutex(false, @"Local\RyokuAgent"))
            {
                bool owned;
                try { owned = mutex.WaitOne(0); } catch (AbandonedMutexException) { owned = true; }
                if (!owned) return 0;

                SynchronizationContext.SetSynchronizationContext(new WindowsFormsSynchronizationContext());
                DoubleSpace.Ui = SynchronizationContext.Current;
                Config.ReloadIfChanged();
                Log.Write($"agent: start (pid {Process.GetCurrentProcess().Id})");

                _proc = Hook;
                _hook = N.SetWindowsHookEx(N.WH_KEYBOARD_LL, _proc, N.GetModuleHandle(null), 0);
                if (_hook == IntPtr.Zero) Log.Write("agent: keyboard hook failed " + Marshal.GetLastWin32Error());

                var timer = new System.Windows.Forms.Timer { Interval = 100 };
                int ticks = 0;
                timer.Tick += (s, e) =>
                {
                    try
                    {
                        Taskbar.Tick();
                        if (++ticks % 20 == 0) Config.ReloadIfChanged();
                    }
                    catch (Exception ex) { Log.Write("tick: " + ex.Message); }
                };
                timer.Start();

                var quit = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\RyokuAgentQuit");
                var ui = SynchronizationContext.Current;
                ThreadPool.RegisterWaitForSingleObject(quit, (st, to) => ui.Post(_ => Application.ExitThread(), null), null, -1, true);
                Microsoft.Win32.SystemEvents.SessionEnding += (s, e) => Taskbar.RestoreAll();

                try { Application.Run(); }
                finally
                {
                    timer.Stop();
                    Taskbar.RestoreAll();
                    if (_hook != IntPtr.Zero) N.UnhookWindowsHookEx(_hook);
                    Log.Write("agent: stop");
                }
            }
            return 0;
        }

        static IntPtr Hook(int nCode, IntPtr wParam, IntPtr lParam)
        {
            if (nCode >= 0)
            {
                try
                {
                    var k = (N.KBDLLHOOKSTRUCT)Marshal.PtrToStructure(lParam, typeof(N.KBDLLHOOKSTRUCT));
                    if (k.dwExtraInfo != N.Mark)
                    {
                        var msg = wParam.ToInt32();
                        var down = msg == N.WM_KEYDOWN || msg == N.WM_SYSKEYDOWN;
                        var up = msg == N.WM_KEYUP || msg == N.WM_SYSKEYUP;
                        if (down && (k.vkCode == N.VK_LWIN || k.vkCode == N.VK_RWIN)) Taskbar.OnWinKey();
                        if (DoubleSpace.OnKey(k.vkCode, down, up)) return (IntPtr)1;
                    }
                }
                catch { }
            }
            return N.CallNextHookEx(_hook, nCode, wParam, lParam);
        }
    }
}
