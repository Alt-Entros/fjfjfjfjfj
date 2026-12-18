using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;

namespace Ryoku.Agent
{
    /// Like on a Mac: a letter or digit, then two spaces in a row -> ". " (the first space becomes a period).
    /// Not in games, fullscreen windows, or the processes from agent.doubleSpaceExclude (terminals, code editors).
    /// A held space (key repeat) never counts; a third space types a plain space.
    static class DoubleSpace
    {
        enum St { Idle, AfterWord, AfterSpace }
        static St _state = St.Idle;
        static long _spaceAt;
        static bool _spaceDown, _swallowUp;
        const int WindowMs = 800;
        public static SynchronizationContext Ui;

        static readonly Dictionary<uint, (string Name, long At)> ProcCache = new Dictionary<uint, (string, long)>();

        /// true = swallow the key
        public static bool OnKey(uint vk, bool down, bool up)
        {
            if (!Config.DoubleSpace) { _state = St.Idle; return false; }
            if (vk == N.VK_SPACE)
            {
                if (up)
                {
                    _spaceDown = false;
                    if (_swallowUp) { _swallowUp = false; return true; }
                    return false;
                }
                if (!down) return false;
                if (_spaceDown) { _state = St.Idle; return false; }   // key repeat of a held space
                _spaceDown = true;
                var now = Stopwatch.GetTimestamp();
                if (_state == St.AfterSpace && Ms(now - _spaceAt) < WindowMs && !Modifiers() && Allowed())
                {
                    _state = St.Idle;
                    _swallowUp = true;
                    Ui.Post(_ => TypePeriod(), null);   // after the hook returns
                    return true;
                }
                _state = _state == St.AfterWord && !Modifiers() ? St.AfterSpace : St.Idle;
                _spaceAt = now;
                return false;
            }
            if (!down) return false;
            switch ((int)vk)
            {
                case N.VK_SHIFT: case N.VK_LSHIFT: case N.VK_RSHIFT: case N.VK_CAPITAL:
                    return false;   // shift / caps lock do not end a word
            }
            _state = IsWordKey(vk) && !Modifiers() ? St.AfterWord : St.Idle;
            return false;
        }

        static double Ms(long ticks) => ticks * 1000.0 / Stopwatch.Frequency;
        static bool Modifiers() => N.Down(N.VK_CONTROL) || N.Down(N.VK_MENU) || N.Down(N.VK_LWIN) || N.Down(N.VK_RWIN);

        /// a letter (any layout: б, ю, ж are OEM keys on the Russian one) or a digit without shift
        static bool IsWordKey(uint vk)
        {
            if (vk >= N.VK_NUMPAD0 && vk <= N.VK_NUMPAD9) return true;
            var fg = N.GetForegroundWindow();
            var hkl = N.GetKeyboardLayout(N.GetWindowThreadProcessId(fg, out _));
            var ch = N.MapVirtualKeyEx(vk, 2 /* MAPVK_VK_TO_CHAR */, hkl);
            if (ch == 0 || (ch & 0x80000000) != 0) return false;   // nothing / dead key
            var c = (char)(ch & 0xFFFF);
            if (char.IsLetter(c)) return true;
            return char.IsDigit(c) && !N.Down(N.VK_SHIFT);
        }

        static bool Allowed()
        {
            var fg = N.GetForegroundWindow();
            if (fg == IntPtr.Zero) return false;
            N.GetWindowThreadProcessId(fg, out var pid);
            var name = ProcName(pid);
            if (name.Length == 0 || Config.Exclude.Contains(name) || Config.Games.Contains(name)) return false;
            return !Fullscreen(fg);
        }

        static string ProcName(uint pid)
        {
            var now = Stopwatch.GetTimestamp();
            if (ProcCache.TryGetValue(pid, out var hit) && Ms(now - hit.At) < 30000) return hit.Name;
            if (ProcCache.Count > 128)
            {
                var stale = new List<uint>();
                foreach (var kv in ProcCache) if (Ms(now - kv.Value.At) >= 30000) stale.Add(kv.Key);
                foreach (var k in stale) ProcCache.Remove(k);
                if (ProcCache.Count > 256) ProcCache.Clear();
            }
            var name = N.ProcessName(pid);
            ProcCache[pid] = (name, now);
            return name;
        }

        /// games and video players cover the whole monitor
        static bool Fullscreen(IntPtr h)
        {
            var cls = N.ClassOf(h);
            if (cls == "Progman" || cls == "WorkerW") return false;
            if (!N.GetWindowRect(h, out var r)) return false;
            var m = N.MonitorRect(N.MonitorFromWindow(h, 2));
            return r.Left <= m.Left && r.Top <= m.Top && r.Right >= m.Right && r.Bottom >= m.Bottom;
        }

        /// Backspace (removes the first space), then "." and a space
        static void TypePeriod()
        {
            N.INPUT K(ushort vk, ushort scan, uint flags) => new N.INPUT { type = N.INPUT_KEYBOARD, u = new N.INPUTUNION { ki = new N.KEYBDINPUT { wVk = vk, wScan = scan, dwFlags = flags, dwExtraInfo = N.Mark } } };
            var inputs = new[]
            {
                K(N.VK_BACK, 0, 0), K(N.VK_BACK, 0, N.KEYEVENTF_KEYUP),
                K(0, '.', N.KEYEVENTF_UNICODE), K(0, '.', N.KEYEVENTF_UNICODE | N.KEYEVENTF_KEYUP),
                K(N.VK_SPACE, 0, 0), K(N.VK_SPACE, 0, N.KEYEVENTF_KEYUP),
            };
            N.SendInput((uint)inputs.Length, inputs, Marshal.SizeOf(typeof(N.INPUT)));
        }
    }
}
