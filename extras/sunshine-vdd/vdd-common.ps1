# Shared helpers for turning the MikeTheTech Virtual Display Driver on/off around Sunshine sessions.
$ErrorActionPreference = 'Stop'

$Script:VddHardwareId = 'Root\MttVDD'
$Script:VddAdapterName = 'Virtual Display Driver'
$Script:LogFile = Join-Path $env:ProgramData 'VDD-Sunshine\vdd.log'
$Script:DefaultWidth = 2560
$Script:DefaultHeight = 1664
$Script:DefaultFps = 120

function Write-VddLog([string]$Message) {
    $dir = Split-Path $Script:LogFile
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
    if ((Test-Path $Script:LogFile) -and (Get-Item $Script:LogFile).Length -gt 1MB) {
        Move-Item $Script:LogFile "$($Script:LogFile).old" -Force
    }
    Add-Content -Path $Script:LogFile -Value ("{0} [{1}] {2}" -f (Get-Date -Format 's'), $PID, $Message)
}

if (-not ('VddDisplay' -as [type])) {
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class VddDisplay {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct DISPLAY_DEVICE {
        public int cb;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString;
        public int StateFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct DEVMODE {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public short dmSpecVersion;
        public short dmDriverVersion;
        public short dmSize;
        public short dmDriverExtra;
        public int dmFields;
        public int dmPositionX;
        public int dmPositionY;
        public int dmDisplayOrientation;
        public int dmDisplayFixedOutput;
        public short dmColor;
        public short dmDuplex;
        public short dmYResolution;
        public short dmTTOption;
        public short dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public short dmLogPixels;
        public int dmBitsPerPel;
        public int dmPelsWidth;
        public int dmPelsHeight;
        public int dmDisplayFlags;
        public int dmDisplayFrequency;
        public int dmICMMethod;
        public int dmICMIntent;
        public int dmMediaType;
        public int dmDitherType;
        public int dmReserved1;
        public int dmReserved2;
        public int dmPanningWidth;
        public int dmPanningHeight;
    }

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern bool EnumDisplayDevices(string lpDevice, int iDevNum, ref DISPLAY_DEVICE lpDisplayDevice, int dwFlags);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern bool EnumDisplaySettings(string deviceName, int modeNum, ref DEVMODE devMode);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern int ChangeDisplaySettingsEx(string lpszDeviceName, ref DEVMODE lpDevMode, IntPtr hwnd, int dwflags, IntPtr lParam);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern int ChangeDisplaySettingsEx(string lpszDeviceName, IntPtr lpDevMode, IntPtr hwnd, int dwflags, IntPtr lParam);

    const int ATTACHED = 0x1;
    const int ENUM_CURRENT = -1;
    const int ENUM_REGISTRY = -2;
    const int DM_POSITION = 0x20, DM_BITSPERPEL = 0x40000, DM_PELSWIDTH = 0x80000, DM_PELSHEIGHT = 0x100000, DM_DISPLAYFREQUENCY = 0x400000;
    const int CDS_UPDATEREGISTRY = 0x1, CDS_NORESET = 0x10000000;

    public class Adapter { public string Name; public string Description; public bool Attached; }
    public class Mode { public int Width; public int Height; public int Hz; }

    static DEVMODE NewMode() { var dm = new DEVMODE(); dm.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE)); return dm; }

    public static List<Adapter> Adapters() {
        var list = new List<Adapter>();
        for (int i = 0; ; i++) {
            var dd = new DISPLAY_DEVICE(); dd.cb = Marshal.SizeOf(dd);
            if (!EnumDisplayDevices(null, i, ref dd, 0)) break;
            list.Add(new Adapter { Name = dd.DeviceName, Description = dd.DeviceString, Attached = (dd.StateFlags & ATTACHED) != 0 });
        }
        return list;
    }

    public static List<Mode> Modes(string device) {
        var list = new List<Mode>();
        for (int i = 0; ; i++) {
            var dm = NewMode();
            if (!EnumDisplaySettings(device, i, ref dm)) break;
            if (dm.dmBitsPerPel != 32) continue;
            list.Add(new Mode { Width = dm.dmPelsWidth, Height = dm.dmPelsHeight, Hz = dm.dmDisplayFrequency });
        }
        return list;
    }

    // Returns {x, y, width, height} of a display's current (or registry) mode.
    public static int[] Bounds(string device) {
        var dm = NewMode();
        if (!EnumDisplaySettings(device, ENUM_CURRENT, ref dm)) return null;
        return new int[] { dm.dmPositionX, dm.dmPositionY, dm.dmPelsWidth, dm.dmPelsHeight };
    }

    // Stages and applies a mode + position for one display (this also attaches it to the desktop).
    public static int Apply(string device, int width, int height, int hz, int x, int y) {
        var dm = NewMode();
        EnumDisplaySettings(device, ENUM_REGISTRY, ref dm);
        dm.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
        dm.dmPelsWidth = width; dm.dmPelsHeight = height; dm.dmDisplayFrequency = hz; dm.dmBitsPerPel = 32;
        dm.dmPositionX = x; dm.dmPositionY = y;
        dm.dmFields = DM_PELSWIDTH | DM_PELSHEIGHT | DM_DISPLAYFREQUENCY | DM_BITSPERPEL | DM_POSITION;
        int r = ChangeDisplaySettingsEx(device, ref dm, IntPtr.Zero, CDS_UPDATEREGISTRY | CDS_NORESET, IntPtr.Zero);
        if (r != 0) return r;
        return ChangeDisplaySettingsEx(null, IntPtr.Zero, IntPtr.Zero, 0, IntPtr.Zero);
    }
}
'@
}

function Get-VddPnpDevice {
    Get-PnpDevice -Class Display -ErrorAction SilentlyContinue |
        Where-Object { $_.HardwareID -contains $Script:VddHardwareId } |
        Select-Object -First 1
}

function Get-VddDisplayName {
    $a = [VddDisplay]::Adapters() | Where-Object { $_.Description -eq $Script:VddAdapterName } | Select-Object -First 1
    if ($a) { return $a.Name }
    return $null
}

# Picks the best supported mode for the requested size/fps; falls back to the MacBook "2K" mode.
function Select-VddMode([string]$Device, [int]$Width, [int]$Height, [int]$Fps) {
    $modes = [VddDisplay]::Modes($Device)
    $pick = {
        param($w, $h)
        $m = $modes | Where-Object { $_.Width -eq $w -and $_.Height -eq $h }
        if (-not $m) { return $null }
        $atOrBelow = $m | Where-Object { $_.Hz -le $Fps } | Sort-Object Hz -Descending | Select-Object -First 1
        if ($atOrBelow) { return $atOrBelow }
        return ($m | Sort-Object Hz | Select-Object -First 1)
    }
    $mode = & $pick $Width $Height
    if (-not $mode) {
        Write-VddLog "Requested ${Width}x${Height} is not in vdd_settings.xml; falling back to $($Script:DefaultWidth)x$($Script:DefaultHeight)"
        $mode = & $pick $Script:DefaultWidth $Script:DefaultHeight
    }
    return $mode
}

function Enable-Vdd([int]$Width, [int]$Height, [int]$Fps) {
    $dev = Get-VddPnpDevice
    if (-not $dev) { throw "Virtual Display Driver device ($($Script:VddHardwareId)) is not installed" }
    if ($dev.Status -ne 'OK') {
        Write-VddLog "Enabling $($dev.InstanceId)"
        Enable-PnpDevice -InstanceId $dev.InstanceId -Confirm:$false
    }

    $name = $null
    for ($i = 0; $i -lt 50 -and -not $name; $i++) {
        $name = Get-VddDisplayName
        if (-not $name) { Start-Sleep -Milliseconds 200 }
    }
    if (-not $name) { throw 'Virtual display did not appear within 10 s' }

    $mode = $null
    for ($i = 0; $i -lt 25 -and -not $mode; $i++) {
        $mode = Select-VddMode $name $Width $Height $Fps
        if (-not $mode) { Start-Sleep -Milliseconds 200 }
    }
    if (-not $mode) { throw "No usable mode on $name" }

    # Place it to the right of every other active display so it never overlaps them.
    $right = 0
    foreach ($a in [VddDisplay]::Adapters()) {
        if (-not $a.Attached -or $a.Name -eq $name) { continue }
        $b = [VddDisplay]::Bounds($a.Name)
        if ($b -and ($b[0] + $b[2]) -gt $right) { $right = $b[0] + $b[2] }
    }

    $r = [VddDisplay]::Apply($name, $mode.Width, $mode.Height, $mode.Hz, $right, 0)
    Write-VddLog ("{0}: {1}x{2}@{3} at x={4} (requested {5}x{6}@{7}) -> result {8}" -f $name, $mode.Width, $mode.Height, $mode.Hz, $right, $Width, $Height, $Fps, $r)
    if ($r -ne 0) { throw "ChangeDisplaySettingsEx failed with $r" }
    return $name
}

function Disable-Vdd {
    $dev = Get-VddPnpDevice
    if ($dev -and $dev.Status -eq 'OK') {
        Write-VddLog "Disabling $($dev.InstanceId)"
        Disable-PnpDevice -InstanceId $dev.InstanceId -Confirm:$false
    }
}
