using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.ServiceProcess;
using System.Text;
using Microsoft.Win32;

namespace Ryoku.Settings
{
    static class Native
    {
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string cls, string title);
        [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
        [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
        [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint msg, UIntPtr wParam, string lParam, uint flags, uint timeout, out UIntPtr result);

        /// WM_SETTINGCHANGE to every window (what Send-RyokuSettingChange does)
        public static void SettingChange(string area) => SendMessageTimeout((IntPtr)0xffff, 0x001A, UIntPtr.Zero, area, 0x0002, 1000, out _);

        public static bool BringToFront(string title)
        {
            var h = FindWindow(null, title);
            if (h == IntPtr.Zero) return false;
            ShowWindow(h, 9); SetForegroundWindow(h);
            return true;
        }
    }

    /// registry: paths like HKCU\Software\... or HKLM\SYSTEM\... (always the 64-bit view)
    static class Reg
    {
        static RegistryKey Open(string path, bool write = false)
        {
            var i = path.IndexOf('\\');
            var hive = path.Substring(0, i).ToUpperInvariant();
            var sub = path.Substring(i + 1);
            var h = hive == "HKLM" ? RegistryHive.LocalMachine : RegistryHive.CurrentUser;
            var root = RegistryKey.OpenBaseKey(h, RegistryView.Registry64);
            return write ? root.CreateSubKey(sub, true) : root.OpenSubKey(sub, false);
        }
        public static object Get(string path, string name)
        {
            try { using (var k = Open(path)) return k?.GetValue(name); } catch { return null; }
        }
        public static bool Exists(string path) { try { using (var k = Open(path)) return k != null; } catch { return false; } }
        public static string[] ValueNames(string path) { try { using (var k = Open(path)) return k?.GetValueNames() ?? new string[0]; } catch { return new string[0]; } }
        public static void Set(string path, string name, object value, RegistryValueKind kind)
        {
            using (var k = Open(path, true)) k.SetValue(name, value, kind);
        }
        public static void Delete(string path, string name) { try { using (var k = Open(path, true)) k?.DeleteValue(name, false); } catch { } }
    }

    /// Task Scheduler through its COM API: Get-ScheduledTask takes ~0.6 s a call, this a few ms
    static class Tasks
    {
        [ThreadStatic] static object _svc;   // one per thread: the first state read runs on a worker thread
        static dynamic Svc()
        {
            if (_svc == null) { dynamic s = Activator.CreateInstance(Type.GetTypeFromProgID("Schedule.Service")); s.Connect(); _svc = s; }
            return _svc;
        }
        /// null when there is no such task, else Ready / Running / Disabled / Queued
        public static string State(string name)
        {
            try
            {
                dynamic t = Svc().GetFolder("\\").GetTask(name);
                int st = t.State;
                switch (st) { case 1: return "Disabled"; case 2: return "Queued"; case 3: return "Ready"; case 4: return "Running"; default: return "Unknown"; }
            }
            catch { return null; }
        }
        public static bool Exists(string name) => State(name) != null;
    }

    static class Sys
    {
        public static string PowerShell => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), @"System32\WindowsPowerShell\v1.0\powershell.exe");
        public static string Env(string name) => Environment.GetEnvironmentVariable(name) ?? "";

        /// Get-Command for programs: PATH + PATHEXT
        public static string Which(string name)
        {
            if (string.IsNullOrEmpty(name)) return null;
            if (name.Contains("\\")) return File.Exists(name) ? name : null;
            var exts = new List<string> { "" };
            if (Path.GetExtension(name).Length == 0) exts.AddRange((Env("PATHEXT").Length > 0 ? Env("PATHEXT") : ".COM;.EXE;.BAT;.CMD").Split(';').Where(e => e.Length > 0));
            var path = Env("PATH") + ";" + (Environment.GetEnvironmentVariable("PATH", EnvironmentVariableTarget.User) ?? "") + ";" + (Environment.GetEnvironmentVariable("PATH", EnvironmentVariableTarget.Machine) ?? "");
            foreach (var dir in path.Split(';').Select(d => d.Trim().Trim('"')).Where(d => d.Length > 0).Distinct(StringComparer.OrdinalIgnoreCase))
            {
                foreach (var e in exts)
                {
                    try { var f = Path.Combine(Environment.ExpandEnvironmentVariables(dir), name + e); if (File.Exists(f)) return f; } catch { }
                }
            }
            return null;
        }

        public static bool ProcessRunning(params string[] names) => names.Any(n => { var p = Process.GetProcessesByName(n); var any = p.Length > 0; foreach (var x in p) x.Dispose(); return any; });

        public static void Open(string target, string args = null)
        {
            var psi = new ProcessStartInfo(target) { UseShellExecute = true };
            if (args != null) psi.Arguments = args;
            Process.Start(psi);
        }

        /// runs a program hidden and returns its stdout (null when it fails or takes too long)
        public static string Capture(string file, string args, int timeoutMs = 4000)
        {
            try
            {
                var psi = new ProcessStartInfo(file, args) { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true, StandardOutputEncoding = Encoding.UTF8 };
                using (var p = Process.Start(psi))
                {
                    var t = p.StandardOutput.ReadToEndAsync();
                    p.StandardError.ReadToEndAsync();
                    if (!p.WaitForExit(timeoutMs)) { try { p.Kill(); } catch { } return null; }
                    return t.Result;
                }
            }
            catch { return null; }
        }

        public static string ServiceStatus(string name)
        {
            try { using (var s = new ServiceController(name)) return s.Status.ToString(); } catch { return null; }
        }

        /// WScript.Shell shortcuts
        public static void MakeShortcut(string lnk, string target, string args, string workDir, string icon, string description)
        {
            dynamic sh = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell"));
            dynamic sc = sh.CreateShortcut(lnk);
            sc.TargetPath = target; sc.Arguments = args ?? ""; sc.WorkingDirectory = workDir ?? "";
            if (!string.IsNullOrEmpty(icon)) sc.IconLocation = icon;
            sc.Description = description ?? "";
            sc.Save();
        }
        public static (string Target, string Args) ReadShortcut(string lnk)
        {
            try { dynamic sh = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell")); dynamic sc = sh.CreateShortcut(lnk); return ((string)sc.TargetPath, (string)sc.Arguments); }
            catch { return ("", ""); }
        }

        /// PowerShell single-quoted literal
        public static string Q(string s) => "'" + (s ?? "").Replace("'", "''") + "'";

        public static string Plural(int n, string one, string few, string many)
        {
            int m10 = n % 10, m100 = n % 100;
            if (m10 == 1 && m100 != 11) return one;
            if (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14)) return few;
            return many;
        }

        public static string When(string iso) => DateTime.TryParse(iso, out var d) ? d.ToString("dd.MM HH:mm") : "";
    }
}
