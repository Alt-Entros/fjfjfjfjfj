<#
.SYNOPSIS
  Ryoku VPN - a companion for Hiddify: bar widget + mini window. Everything else is Hiddify's.

.DESCRIPTION
  .\modules\vpn\vpn.ps1               mini window: state, servers of the active Hiddify profile (click one to switch), ping
  .\modules\vpn\vpn.ps1 open          bring up Hiddify itself (connect / disconnect, subscriptions, TUN, routing)
  .\modules\vpn\vpn.ps1 ping          URL test of the servers
  .\modules\vpn\vpn.ps1 exit          stop the agent
  .\modules\vpn\vpn.ps1 status        what the bar widget sees
  .\modules\vpn\vpn.ps1 install       agent at logon (no admin); also removes the old Ryoku Xray if it is still there
  .\modules\vpn\vpn.ps1 uninstall     remove the agent task

  Nothing here touches traffic: no cores, no proxy, no TUN. The agent only reads Hiddify's Clash API
  (address and secret from Hiddify's current-config.json, written on every connect: %APPDATA%\Hiddify\hiddify\data,
  or in TUN mode since 5.x %ProgramData%\Hiddify\AdminBgService\core\work\data) and asks it
  to switch the selected server. State and log: %LOCALAPPDATA%\Ryoku\vpn.
#>
param(
    [Parameter(Position = 0)]
    [ValidateSet('show', 'open', 'ping', 'exit', 'agent', 'install', 'uninstall', 'status', 'legacy')]
    [string]$Command = 'show',
    [switch]$Elevated,   # internal: started by our own non-admin half
    [string]$State       # internal: the user's state folder, handed to that elevated half
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path (Split-Path $PSScriptRoot)   # modules\vpn -> the rice
. (Join-Path $Root 'lib\autostart.ps1')
if ($State) { $env:RYOKU_STATE = $State }
. (Join-Path $Root 'lib\state.ps1')
$State = Get-RyokuStateDir
$TaskName = 'Ryoku VPN'
$MutexName = 'Local\RyokuVpnAgent'
$VpnData = Join-Path $State 'vpn'
$CmdFile = Join-Path $VpnData 'cmd'
$StatusFile = Join-Path $VpnData 'status.json'
# Hiddify writes the config of the running connection to one of these: the app's own data folder (system proxy,
# older versions) or, since 5.x in TUN mode, the folder of its admin service HiddifyAdminBG (readable by Users).
# The other file keeps a stale secret, so the agent tries the newest first and keeps the one that answers.
$HiddifyConfigs = @(
    (Join-Path $env:ProgramData 'Hiddify\AdminBgService\core\work\data\current-config.json'),
    (Join-Path $env:APPDATA 'Hiddify\hiddify\data\current-config.json')
)
$TestUrl = 'http://cp.cloudflare.com'
$Utf8 = New-Object System.Text.UTF8Encoding($false)
if (-not (Test-Path -LiteralPath $VpnData)) { New-Item -ItemType Directory -Force $VpnData | Out-Null }

function Get-HiddifyExe {
    foreach ($p in @((Join-Path $env:ProgramFiles 'Hiddify\Hiddify.exe'), (Join-Path $env:LOCALAPPDATA 'Programs\Hiddify\Hiddify.exe'))) {
        if (Test-Path -LiteralPath $p) { return $p }
    }
    return $null
}

function Write-VpnLog([string]$Text) {
    $p = Join-Path $VpnData 'vpn.log'
    try {
        if ((Test-Path -LiteralPath $p) -and (Get-Item -LiteralPath $p).Length -gt 256KB) { Remove-Item -LiteralPath $p -Force }
        [IO.File]::AppendAllText($p, "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $Text`r`n", $Utf8)
    } catch { }
}

# YASB reads status.json every 2 s: write a temp file and swap it in
function Write-VpnFile([string]$Path, [string]$Text) {
    $tmp = "$Path.tmp"
    [IO.File]::WriteAllText($tmp, $Text, $Utf8)
    try { Move-Item -LiteralPath $tmp -Destination $Path -Force } catch { [IO.File]::WriteAllText($Path, $Text, $Utf8); Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue }
}

function Get-VpnColors {
    $c = @{ paper = '#000000'; paper_lift = '#0a0a0a'; keycap = '#17171a'; ink = '#cdc4ba'; ink_dim = '#b0a9a0'; ink_muted = '#958f87'
            ink_faint = '#7a756e'; sun = '#e2342a'; inverse_surface = '#cdc4ba'; inverse_on_surface = '#000000'; alert = '#e2342a' }
    $p = Join-Path $State 'colors.json'
    if (Test-Path -LiteralPath $p) {
        try {
            $s = [IO.File]::ReadAllText($p, [Text.Encoding]::UTF8) | ConvertFrom-Json
            foreach ($k in @($c.Keys)) { if ($s.colors.$k) { $c[$k] = "$($s.colors.$k)" } }
        } catch { }
    }
    return $c
}

# The bar label is "{data[dot]}{data[text]}". YASB's custom widget does not fill {data[...]} inside <span> of the
# template, so the colored dot comes as HTML in the data (Qt renders it: the label's text format is automatic).
function Get-BarDot([string]$Glyph, [string]$Hex) {
    return "<span style=`"color:$($Hex.Substring(0, 7))`">$Glyph</span>&nbsp;&nbsp;"
}
function ConvertTo-BarText([string]$Text) { return [Net.WebUtility]::HtmlEncode($Text) }

function Write-OffStatus([string]$Tip = 'Ryoku VPN: агент не запущен') {
    $c = Get-VpnColors
    $s = [ordered]@{ state = 'off'; dot = (Get-BarDot ([string][char]0x25CB) $c.ink_faint); text = 'VPN'; alt = 'Hiddify'; tip = $Tip; pid = 0 }
    Write-VpnFile $StatusFile (ConvertTo-Json -InputObject $s -Compress)
}

function Test-Admin { ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) }

function Invoke-AsAdmin([string]$Cmd) {
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", $Cmd, '-Elevated', '-State', "`"$State`"")
    try { $p = Start-Process powershell.exe -Verb RunAs -Wait -PassThru -ArgumentList $a }
    catch { throw 'права администратора не выданы' }
    if ($p.ExitCode -ne 0) { throw "$Cmd не удался (журнал - $VpnData\vpn.log)" }
}

function Test-AgentRunning {
    $m = $null
    try {
        if ([Threading.Mutex]::TryOpenExisting($MutexName, [ref]$m)) { $m.Dispose(); return $true }
        return $false
    } catch { return $true }
}

function Send-AgentCommand([string]$Cmd) { [IO.File]::WriteAllText($CmdFile, $Cmd, [Text.Encoding]::ASCII) }

function Start-Agent {
    if (Test-AgentRunning) { return $true }
    if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) { Start-ScheduledTask -TaskName $TaskName }
    else { Start-Process wscript.exe -ArgumentList "`"$(Join-Path $Root 'lib\run-hidden.vbs')`" `"$PSCommandPath`" agent" }
    for ($i = 0; $i -lt 40; $i++) { if (Test-AgentRunning) { return $true }; Start-Sleep -Milliseconds 250 }
    return $false
}

function Update-Bar {
    # the widget is in YASB's config only while Hiddify is installed: re-render it
    try { & (Join-Path $Root 'ryomat.ps1') apply *> $null } catch { Write-Host "  !  ryomat apply: $($_.Exception.Message)" }
}

# ================================================= the old Ryoku Xray (own cores, TUN, subscriptions)
$LegacyBin = Join-Path $env:ProgramFiles 'Ryoku\xray'
$LegacyData = Join-Path $State 'xray'
$LegacyTask = 'Ryoku Xray'
function Test-Legacy {
    (Test-Path -LiteralPath $LegacyBin) -or (Test-Path -LiteralPath $LegacyData) -or [bool](Get-ScheduledTask -TaskName $LegacyTask -ErrorAction SilentlyContinue)
}
function Remove-LegacyXray {
    # 1. its tray: 'exit' stops the cores and puts back the system proxy it replaced
    $running = $false; $m = $null
    try { if ([Threading.Mutex]::TryOpenExisting('Local\RyokuXrayTray', [ref]$m)) { $m.Dispose(); $running = $true } } catch { $running = $true }
    if ($running -and (Test-Path -LiteralPath $LegacyData)) {
        [IO.File]::WriteAllText((Join-Path $LegacyData 'cmd'), 'exit', [Text.Encoding]::ASCII)
        for ($i = 0; $i -lt 40; $i++) {
            Start-Sleep -Milliseconds 250
            try { if (-not [Threading.Mutex]::TryOpenExisting('Local\RyokuXrayTray', [ref]$m)) { break }; $m.Dispose() } catch { }
        }
    }
    # 2. the task (also kills a tray that did not listen) and whatever cores are left
    Unregister-RyokuTask $LegacyTask '*xray.ps1*tray*'
    Get-Process -Name 'xray', 'sing-box' -ErrorAction SilentlyContinue | Where-Object {
        try { $_.Path -and $_.Path.StartsWith($LegacyBin, [StringComparison]::OrdinalIgnoreCase) } catch { $false }
    } | ForEach-Object { try { $_.Kill(); [void]$_.WaitForExit(3000) } catch { } }
    # 3. the system proxy, only if it still points at the old Xray (127.0.0.1:10809)
    $k = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    $cur = Get-ItemProperty -LiteralPath $k -ErrorAction SilentlyContinue
    if ("$($cur.ProxyServer)" -match '127\.0\.0\.1:10809') {
        $b = $null
        try { $b = [IO.File]::ReadAllText((Join-Path $LegacyData 'proxy-backup.json')) | ConvertFrom-Json } catch { }
        if ($b -and $b.server -and "$($b.server)" -notmatch '127\.0\.0\.1:10809') {   # what was there before (Hiddify's): back
            Set-ItemProperty -LiteralPath $k -Name ProxyServer -Value "$($b.server)"
            Set-ItemProperty -LiteralPath $k -Name ProxyOverride -Value "$($b.override)"
            Set-ItemProperty -LiteralPath $k -Name ProxyEnable -Value ([int]$b.enable) -Type DWord
        } else {
            Set-ItemProperty -LiteralPath $k -Name ProxyEnable -Value 0 -Type DWord
        }
        if (-not ('Ryoku.VpnInet' -as [type])) {
            Add-Type -Namespace Ryoku -Name VpnInet -MemberDefinition '[DllImport("wininet.dll", SetLastError = true)] public static extern bool InternetSetOption(System.IntPtr h, int o, System.IntPtr b, int l);'
        }
        [void][Ryoku.VpnInet]::InternetSetOption([IntPtr]::Zero, 39, [IntPtr]::Zero, 0)   # SETTINGS_CHANGED
        [void][Ryoku.VpnInet]::InternetSetOption([IntPtr]::Zero, 37, [IntPtr]::Zero, 0)   # REFRESH
    }
    # 4. files: the cores, the Start menu link, its cache (subscription, configs, logs)
    Remove-Item -LiteralPath $LegacyBin -Recurse -Force -ErrorAction SilentlyContinue
    $pf = Join-Path $env:ProgramFiles 'Ryoku'
    if ((Test-Path -LiteralPath $pf) -and -not (Get-ChildItem -LiteralPath $pf -Force)) { Remove-Item -LiteralPath $pf -Force }
    Remove-Item -LiteralPath (Join-Path ([Environment]::GetFolderPath('Programs')) 'Ryoku\Ryoku Xray.lnk') -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $LegacyData -Recurse -Force -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $LegacyBin) { throw "не удалось удалить $LegacyBin" }
    Write-VpnLog 'old Ryoku Xray removed'
}

# ==================================================================== commands
switch ($Command) {
    'install' {
        try {
            if (Test-Legacy) {
                Write-Host 'Ryoku VPN: убираю старый Ryoku Xray (ядра, задача, прокси)...'
                if (Test-Admin) { Remove-LegacyXray } else { Invoke-AsAdmin 'legacy' }
                Write-Host '  ok  старый Ryoku Xray удалён'
            }
            if (-not (Get-HiddifyExe)) { Write-Host '  !  Hiddify не установлен: виджет появится, когда он будет (install.ps1 ставит его)' }
            if (Test-AgentRunning) { Send-AgentCommand 'exit'; for ($i = 0; $i -lt 40 -and (Test-AgentRunning); $i++) { Start-Sleep -Milliseconds 250 } }
            Register-RyokuTask $TaskName $PSCommandPath 'agent'
            Start-ScheduledTask -TaskName $TaskName
            Write-Host "  ok  задача «$TaskName»: агент при входе (без прав администратора)"
            Update-Bar
        } catch {
            Write-Host "  x  $($_.Exception.Message)" -ForegroundColor Red
            Write-VpnLog "install failed: $($_.Exception.Message)"
            exit 1
        }
        return
    }
    'legacy' {
        try { Remove-LegacyXray }
        catch { Write-Host "  x  $($_.Exception.Message)" -ForegroundColor Red; Write-VpnLog "legacy: $($_.Exception.Message)"; Start-Sleep -Seconds 8; exit 1 }
        return
    }
    'uninstall' {
        if (Test-AgentRunning) { Send-AgentCommand 'exit'; for ($i = 0; $i -lt 40 -and (Test-AgentRunning); $i++) { Start-Sleep -Milliseconds 250 } }
        Unregister-RyokuTask $TaskName '*vpn.ps1*agent*'
        Write-OffStatus 'Ryoku VPN выключен (.\modules\vpn\vpn.ps1 install)'
        Write-Host '  ok  агент Ryoku VPN убран (виджет выключается в Ryoku Settings -> Бар)'
        return
    }
    'status' {
        if (Test-Path -LiteralPath $StatusFile) { [IO.File]::ReadAllText($StatusFile) } else { 'no status (agent never ran)' }
        return
    }
    'exit' { if (Test-AgentRunning) { Send-AgentCommand 'exit' }; return }
    'agent' { }   # below
    default {
        if (-not (Start-Agent)) { throw "агент Ryoku VPN не запустился ($VpnData\vpn.log)" }
        Send-AgentCommand $Command
        return
    }
}

# ===================================================================== the agent
try { $script:Mutex = New-Object Threading.Mutex($false, $MutexName) } catch { return }
if (-not $script:Mutex.WaitOne(0)) { return }   # one agent only; a second start just exits

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml, System.Windows.Forms
if (-not ('Ryoku.VpnUi' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
namespace Ryoku {
public static class VpnUi {
    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, IntPtr pid);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
    [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
    [DllImport("user32.dll")] static extern bool AttachThreadInput(uint a, uint b, bool attach);
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] static extern bool BringWindowToTop(IntPtr h);

    // bring a window up even though the click went to YASB (foreground lock)
    public static void Activate(IntPtr h) {
        IntPtr fg = GetForegroundWindow();
        uint fgt = GetWindowThreadProcessId(fg, IntPtr.Zero), me = GetCurrentThreadId();
        bool att = fgt != 0 && fgt != me && AttachThreadInput(me, fgt, true);
        BringWindowToTop(h);
        SetForegroundWindow(h);
        if (att) AttachThreadInput(me, fgt, false);
    }

    // Hiddify (Flutter) hides its window to the tray: find it by process and show it again
    public static bool ShowFlutterWindow(int pid) {
        IntPtr found = IntPtr.Zero;
        EnumWindows(delegate (IntPtr h, IntPtr l) {
            uint p; GetWindowThreadProcessId(h, out p);
            if (p != (uint)pid) return true;
            StringBuilder sb = new StringBuilder(64);
            GetClassName(h, sb, 64);
            if (sb.ToString() != "FLUTTER_RUNNER_WIN32_WINDOW") return true;
            found = h; return false;
        }, IntPtr.Zero);
        if (found == IntPtr.Zero) return false;
        ShowWindow(found, IsIconic(found) ? 9 : 5);   // SW_RESTORE : SW_SHOW
        Activate(found);
        return true;
    }
}
}
'@
}

# Clash API calls: also used by the ping runspace, so kept as source text
$ClashLib = @'
function Invoke-Clash([hashtable]$Api, [string]$Method, [string]$Path, [string]$Body, [int]$TimeoutMs = 1500) {
    $r = [Net.HttpWebRequest]::Create($Api.Base + $Path)
    $r.Method = $Method; $r.Proxy = $null; $r.Timeout = $TimeoutMs; $r.ReadWriteTimeout = $TimeoutMs
    if ($Api.Secret) { $r.Headers['Authorization'] = "Bearer $($Api.Secret)" }
    if ($Body) {
        $b = [Text.Encoding]::UTF8.GetBytes($Body)
        $r.ContentType = 'application/json'; $r.ContentLength = $b.Length
        $s = $r.GetRequestStream(); $s.Write($b, 0, $b.Length); $s.Close()
    }
    $resp = $r.GetResponse()
    try { $t = (New-Object IO.StreamReader($resp.GetResponseStream(), [Text.Encoding]::UTF8)).ReadToEnd() } finally { $resp.Close() }
    if ($t) { return ($t | ConvertFrom-Json) }
}
'@
. ([scriptblock]::Create($ClashLib))

$script:Api = $null           # the API that answered last (used by the server switch and the ping too)
$script:ApiCache = @{}         # config path -> @{ Stamp; Api }
$script:ApiErr = ''
$script:H = @{ State = 'closed'; Mode = ''; Group = ''; Now = ''; Server = ''; Items = @() }
$script:Delays = @{}           # name -> ms from our last ping (0 = no answer)
$script:Err = ''
$script:Op = $null
$script:LastStatus = ''
$script:HiddenAt = [datetime]::MinValue
$script:Refreshing = $false
$script:ListSig = ''
$script:Tick = 0
$script:ColorsStamp = $null

# ================================================================ Hiddify state
# where its Clash API listens and with which secret: from the config of the current connection
function Read-HiddifyApi([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { $script:ApiCache.Remove($Path); return $null }
    $stamp = (Get-Item -LiteralPath $Path).LastWriteTimeUtc
    $hit = $script:ApiCache[$Path]
    if ($hit -and $hit.Stamp -eq $stamp) { return $hit.Api }
    try {
        $c = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8) | ConvertFrom-Json
        $ctl = "$($c.experimental.clash_api.external_controller)"
        if (-not $ctl) { throw 'в конфиге Hiddify нет clash_api' }
        if ($ctl.StartsWith(':')) { $ctl = "127.0.0.1$ctl" }
        $ctl = $ctl -replace '^(0\.0\.0\.0|\[::\])', '127.0.0.1'
        $tun = @($c.inbounds | Where-Object { $_.type -eq 'tun' }).Count -gt 0
        $api = @{ Base = "http://$ctl"; Secret = "$($c.experimental.clash_api.secret)"; Tun = $tun; Stamp = $stamp; Path = $Path }
        $script:ApiCache[$Path] = @{ Stamp = $stamp; Api = $api }
        $script:ApiErr = ''
        return $api
    } catch {   # half-written file: try again on the next poll, log once
        $script:ApiCache.Remove($Path)
        if ($script:ApiErr -ne $_.Exception.Message) { $script:ApiErr = $_.Exception.Message; Write-VpnLog "$($Path): $($script:ApiErr)" }
        return $null
    }
}
# every config that exists, the most recently written first
function Get-HiddifyApiCandidates {
    return @($HiddifyConfigs | ForEach-Object { Read-HiddifyApi $_ } | Where-Object { $_ } | Sort-Object { $_.Stamp } -Descending)
}
# the API that answered on the last poll, else the newest config
function Get-HiddifyApi {
    if ($script:Api) { return $script:Api }
    return (Get-HiddifyApiCandidates | Select-Object -First 1)
}

function Get-Prop($Obj, [string]$Name) { $p = $Obj.PSObject.Properties[$Name]; if ($p) { return $p.Value }; return $null }

$HideMark = [string][char]0xA7 + 'hide' + [char]0xA7   # Hiddify's "§hide§" outbounds
function Get-ProxyLabel([string]$Name) {
    switch ($Name) {
        'lowest' { return 'Авто · мин. пинг' }
        'balance' { return 'Баланс' }
    }
    return $Name.Replace($HideMark, '').Trim()
}

function Update-Hiddify {
    $h = @{ State = 'closed'; Mode = ''; Group = ''; Now = ''; Server = ''; Items = @() }
    if (-not (Get-HiddifyExe)) { $h.State = 'missing'; $script:H = $h; return }
    # the one that answered last time first, then the rest newest first: a stale secret gets 401, a dead port refuses
    $px = $null; $api = $null
    $cands = @(Get-HiddifyApiCandidates)
    if ($script:Api) { $cur = @($cands | Where-Object { $_.Path -eq $script:Api.Path }); $cands = $cur + @($cands | Where-Object { $_.Path -ne $script:Api.Path }) }
    foreach ($c in $cands) {
        try { $px = (Invoke-Clash $c 'GET' '/proxies').proxies; $api = $c; break } catch { }
    }
    if ($api -and -not ($script:Api -and $script:Api.Path -eq $api.Path -and $script:Api.Stamp -eq $api.Stamp)) { Write-VpnLog "clash api: $($api.Base) from $($api.Path)" }
    $script:Api = $api
    if ($api) {
        try {
            $names = @($px.PSObject.Properties.Name)
            $grp = if ($names -contains 'select') { 'select' } else { $names | Where-Object { (Get-Prop $px $_).type -eq 'Selector' -and $_ -ne 'GLOBAL' } | Select-Object -First 1 }
            $h.State = 'on'
            $h.Mode = if ($api.Tun) { 'TUN' } else { 'PROXY' }
            if ($grp) {
                $g = Get-Prop $px $grp
                $h.Group = $grp
                $h.Now = "$($g.now)"
                $real = $h.Now   # through 'lowest' / 'balance' to the server actually used
                for ($i = 0; $i -lt 4; $i++) { $p = Get-Prop $px $real; if ($p -and $p.all -and $p.now) { $real = "$($p.now)" } else { break } }
                $h.Server = if ($real -ne $h.Now) { "$(Get-ProxyLabel $real) (авто)" } else { Get-ProxyLabel $real }
                $items = @()
                foreach ($n in @($g.all)) {
                    if ("$n".Contains($HideMark)) { continue }
                    $p = Get-Prop $px "$n"
                    $hist = @($p.history | Where-Object { $_ })
                    $d = if ($script:Delays.ContainsKey("$n")) { [int]$script:Delays["$n"] } elseif ($hist.Count) { [int]$hist[$hist.Count - 1].delay } else { -1 }
                    $items += [pscustomobject]@{ Name = "$n"; Label = Get-ProxyLabel "$n"; Delay = $d }
                }
                $h.Items = $items
            }
        } catch { }   # refused: Hiddify is not connected (or not running)
    }
    if ($h.State -ne 'on') {
        $h.State = if (Get-Process -Name 'Hiddify', 'HiddifyCli' -ErrorAction SilentlyContinue) { 'off' } else { 'closed' }
        $script:Delays = @{}
    }
    $script:H = $h
}

# what the YASB widget shows (custom widget, return_format json)
function Write-Status {
    $h = $script:H; $c = $script:Colors
    $dot = [string][char]0x25CF; $ring = [string][char]0x25CB
    $alt = if ($h.Server) { $h.Server } else { 'Hiddify' }
    if ($alt.Length -gt 26) { $alt = $alt.Substring(0, 25) + [char]0x2026 }
    $s = [ordered]@{ state = $h.State; dot = ''; text = 'VPN'; alt = (ConvertTo-BarText $alt); tip = ''; pid = $PID }
    switch ($h.State) {
        'on' { $s.dot = Get-BarDot $dot $c.sun; $s.text = $h.Mode; $s.tip = "Hiddify · $($h.Server) · $($h.Mode)" }
        'off' { $s.dot = Get-BarDot $ring $c.ink_faint; $s.tip = 'Hiddify не подключён · клик - окно, ПКМ - Hiddify' }
        'missing' { $s.dot = Get-BarDot $dot $c.alert; $s.tip = 'Hiddify не установлен' }
        default { $s.dot = Get-BarDot $ring $c.ink_faint; $s.tip = 'Hiddify не запущен · ПКМ - открыть' }
    }
    $j = ConvertTo-Json -InputObject $s -Compress
    if ($j -eq $script:LastStatus) { return }
    try { Write-VpnFile $StatusFile $j; $script:LastStatus = $j } catch { }
}

function Open-Hiddify {
    $exe = Get-HiddifyExe
    if (-not $exe) { $script:Err = 'Hiddify не установлен.'; return }
    foreach ($p in @(Get-Process -Name 'Hiddify' -ErrorAction SilentlyContinue)) { if ([Ryoku.VpnUi]::ShowFlutterWindow($p.Id)) { return } }
    Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe)
}

function Select-Server([string]$Name) {
    $api = Get-HiddifyApi
    if (-not $api -or -not $script:H.Group) { return }
    try {
        Invoke-Clash $api 'PUT' "/proxies/$([Uri]::EscapeDataString($script:H.Group))" (ConvertTo-Json -InputObject @{ name = $Name } -Compress) | Out-Null
        $script:Err = ''
        Write-VpnLog "server: $Name"
    } catch { $script:Err = "Hiddify не переключил сервер: $($_.Exception.Message)" }
    Update-All
}

# URL test of the whole group in a runspace (up to ~5 s): the window stays alive
function Start-Ping {
    $api = Get-HiddifyApi
    if ($script:Op -or -not $api -or -not $script:H.Group -or $script:H.State -ne 'on') { return }
    $path = "/group/$([Uri]::EscapeDataString($script:H.Group))/delay?url=$([Uri]::EscapeDataString($TestUrl))&timeout=5000"
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript("param(`$api, `$path) `$ErrorActionPreference = 'Stop'; $ClashLib; Invoke-Clash `$api 'GET' `$path '' 20000").AddArgument($api).AddArgument($path)
    $script:Op = @{ PS = $ps; Handle = $ps.BeginInvoke(); Names = @($script:H.Items | ForEach-Object { $_.Name }) }
    Update-All
}
function Complete-Ping {
    $op = $script:Op
    if (-not $op -or -not $op.Handle.IsCompleted) { return }
    $script:Op = $null
    try {
        $out = $op.PS.EndInvoke($op.Handle)
        $res = if ($out.Count) { $out[$out.Count - 1] } else { $null }
        $d = @{}
        foreach ($n in $op.Names) { $v = if ($res) { Get-Prop $res $n } else { $null }; $d[$n] = if ($v) { [int]$v } else { 0 } }   # missing = no answer
        $script:Delays = $d
        $script:Err = ''
    } catch {
        $e = $_.Exception; while ($e.InnerException) { $e = $e.InnerException }
        $script:Err = "Пинг: $($e.Message)"
    }
    $op.PS.Dispose()
    Update-All
}

# ===================================================================== palette
function ConvertTo-WpfColor([string]$Hex, [double]$Alpha = 1) {
    $h = $Hex.TrimStart('#')
    $c = [System.Windows.Media.Color]::FromRgb([Convert]::ToByte($h.Substring(0, 2), 16), [Convert]::ToByte($h.Substring(2, 2), 16), [Convert]::ToByte($h.Substring(4, 2), 16))
    $c.A = [byte][math]::Round(255 * $Alpha)
    return $c
}
function Update-Palette {
    $c = Get-VpnColors
    $script:Colors = $c
    $map = [ordered]@{
        Paper = @($c.paper, 1); Keycap = @($c.keycap, 1)
        Ink = @($c.ink, 1); InkDim = @($c.ink_dim, 1); InkFaint = @($c.ink_faint, 1)
        Sun = @($c.sun, 1); Bone = @($c.inverse_surface, 1); InkOnBone = @($c.inverse_on_surface, 1); Alert = @($c.alert, 1)
        Line = @($c.ink, 0.26); LineSoft = @($c.ink, 0.13); LineStrong = @($c.ink, 0.42)
        Tint5 = @($c.ink, 0.05); Tint10 = @($c.ink, 0.10); Tint16 = @($c.ink, 0.16)
    }
    foreach ($k in $map.Keys) { $script:Win.Resources[$k] = [System.Windows.Media.SolidColorBrush]::new((ConvertTo-WpfColor $map[$k][0] $map[$k][1])) }
}

# ====================================================================== window
$Xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Ryoku VPN" Width="320" SizeToContent="Height" WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        ResizeMode="NoResize" ShowInTaskbar="False" Topmost="True" UseLayoutRounding="True" FontFamily="{DynamicResource FUi}">
  <Window.Resources>
    <Style TargetType="{x:Type ScrollBar}">
      <Setter Property="Width" Value="10"/>
      <Setter Property="MinWidth" Value="10"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="{x:Type ScrollBar}">
        <Grid Background="Transparent">
          <Track x:Name="PART_Track" IsDirectionReversed="True">
            <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="{x:Type Thumb}">
              <Border Width="4" CornerRadius="2" Background="{DynamicResource LineStrong}" HorizontalAlignment="Center"/>
            </ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
          </Track>
        </Grid>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="RyoPrimary" TargetType="{x:Type Button}">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="Foreground" Value="{DynamicResource InkOnBone}"/>
      <Setter Property="FontFamily" Value="{DynamicResource FMono}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="{x:Type Button}">
        <Border x:Name="B" CornerRadius="6" BorderThickness="1" BorderBrush="{DynamicResource Bone}" Background="{DynamicResource Bone}" Padding="{TemplateBinding Padding}">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Opacity" Value="0.86"/></Trigger>
          <Trigger Property="IsPressed" Value="True"><Setter TargetName="B" Property="Opacity" Value="0.72"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="RyoItem" TargetType="{x:Type ListBoxItem}">
      <Setter Property="Foreground" Value="{DynamicResource InkDim}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="{x:Type ListBoxItem}">
        <Border x:Name="B" CornerRadius="4" Padding="10,7" Margin="0,1" Background="Transparent"><ContentPresenter/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="{DynamicResource Tint5}"/><Setter Property="Foreground" Value="{DynamicResource Ink}"/></Trigger>
          <Trigger Property="IsSelected" Value="True"><Setter TargetName="B" Property="Background" Value="{DynamicResource Bone}"/><Setter Property="Foreground" Value="{DynamicResource InkOnBone}"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
  </Window.Resources>

  <Border CornerRadius="6" BorderThickness="1" BorderBrush="{DynamicResource Line}" Background="{DynamicResource Paper}">
    <StackPanel>
      <Grid Margin="16,14,16,12">
        <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
        <Border Width="28" Height="28" CornerRadius="4" Background="{DynamicResource Sun}">
          <TextBlock x:Name="Seal" FontFamily="{DynamicResource FJp}" FontSize="15" Foreground="{DynamicResource Paper}" HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
        <StackPanel Grid.Column="1" Margin="12,0,8,0" VerticalAlignment="Center">
          <TextBlock x:Name="Title" FontFamily="{DynamicResource FMono}" FontSize="12" FontWeight="Bold" Foreground="{DynamicResource Ink}" TextTrimming="CharacterEllipsis"/>
          <TextBlock x:Name="StateText" FontFamily="{DynamicResource FMono}" FontSize="10" Foreground="{DynamicResource InkFaint}" TextTrimming="CharacterEllipsis" Margin="0,2,0,0"/>
        </StackPanel>
        <Ellipse x:Name="Dot" Grid.Column="2" Width="10" Height="10" VerticalAlignment="Center"/>
      </Grid>
      <Border Height="1" Background="{DynamicResource LineSoft}"/>

      <Grid Margin="16,12,16,6">
        <TextBlock x:Name="ServersLabel" FontFamily="{DynamicResource FMono}" FontSize="10" Foreground="{DynamicResource InkFaint}"/>
        <TextBlock x:Name="PingLink" HorizontalAlignment="Right" FontFamily="{DynamicResource FMono}" FontSize="10" Foreground="{DynamicResource InkFaint}" Cursor="Hand"/>
      </Grid>
      <ListBox x:Name="Servers" Margin="8,0,8,8" MaxHeight="264" Background="Transparent" BorderThickness="0" Padding="0"
               ScrollViewer.HorizontalScrollBarVisibility="Disabled" ItemContainerStyle="{StaticResource RyoItem}"/>
      <TextBlock x:Name="EmptyText" Margin="16,0,16,12" FontSize="12" Foreground="{DynamicResource InkFaint}" TextWrapping="Wrap"/>
      <Border Height="1" Background="{DynamicResource LineSoft}"/>

      <StackPanel Margin="16,12,16,14">
        <Button x:Name="OpenBtn" Style="{StaticResource RyoPrimary}" Padding="14,10" FontSize="12"/>
        <TextBlock x:Name="HintText" Margin="0,8,0,0" FontSize="11" Foreground="{DynamicResource InkFaint}" TextWrapping="Wrap"/>
        <TextBlock x:Name="ErrorText" Margin="0,6,0,0" FontSize="11.5" Foreground="{DynamicResource Alert}" TextWrapping="Wrap"/>
      </StackPanel>
    </StackPanel>
  </Border>
</Window>
'@

$script:Win = [System.Windows.Markup.XamlReader]::Parse($Xaml)
$script:Win.Resources['FUi'] = [System.Windows.Media.FontFamily]::new('Space Grotesk, Segoe UI')
$script:Win.Resources['FMono'] = [System.Windows.Media.FontFamily]::new('SpaceMono Nerd Font, Cascadia Mono, Consolas')
$script:Win.Resources['FJp'] = [System.Windows.Media.FontFamily]::new('Noto Sans JP, Yu Gothic UI, Meiryo')
$ui = @{}
foreach ($n in 'Seal', 'Title', 'StateText', 'Dot', 'ServersLabel', 'PingLink', 'Servers', 'EmptyText', 'OpenBtn', 'HintText', 'ErrorText') { $ui[$n] = $script:Win.FindName($n) }
$script:Ui = $ui
$ui.Seal.Text = [string][char]0x63A5   # 接 - "connect", as on the Network page of Ryoku Settings
$ui.Title.Text = 'VPN  ·  HIDDIFY'
$ui.ServersLabel.Text = 'СЕРВЕРЫ'
$ui.OpenBtn.Content = 'ОТКРЫТЬ HIDDIFY'
$ui.HintText.Text = 'Подключение, подписки, TUN и правила - в самом Hiddify.'
Update-Palette

function Set-Res($El, $Prop, [string]$Key) { $El.SetResourceReference($Prop, $Key) }

function Update-Ui {
    $u = $script:Ui; $h = $script:H
    $script:Refreshing = $true
    try {
        $on = $h.State -eq 'on'
        $u.StateText.Text = switch ($h.State) {
            'on' { "ПОДКЛЮЧЕНО  ·  $($h.Mode)  ·  $($h.Server)" }
            'off' { 'НЕ ПОДКЛЮЧЕНО' }
            'missing' { 'HIDDIFY НЕ УСТАНОВЛЕН' }
            default { 'HIDDIFY НЕ ЗАПУЩЕН' }
        }
        Set-Res $u.StateText ([System.Windows.Controls.TextBlock]::ForegroundProperty) $(if ($on) { 'Ink' } elseif ($h.State -eq 'missing') { 'Alert' } else { 'InkFaint' })
        Set-Res $u.Dot ([System.Windows.Shapes.Shape]::FillProperty) $(if ($on) { 'Sun' } elseif ($h.State -eq 'missing') { 'Alert' } else { 'LineStrong' })

        $items = @($h.Items)
        $sig = (($items | ForEach-Object { "$($_.Name)=$($_.Delay)" }) -join "`n") + "|$($h.Now)"
        if ($sig -ne $script:ListSig) {
            $script:ListSig = $sig
            $u.Servers.Items.Clear()
            foreach ($it in $items) {
                $g = New-Object System.Windows.Controls.Grid
                [void]$g.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = [System.Windows.GridLength]::new(14) }))
                [void]$g.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition))
                [void]$g.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = [System.Windows.GridLength]::Auto }))
                $e = New-Object System.Windows.Shapes.Ellipse -Property @{ Width = 6; Height = 6; HorizontalAlignment = 'Left'; VerticalAlignment = 'Center' }
                if ($it.Name -eq $h.Now) { Set-Res $e ([System.Windows.Shapes.Shape]::FillProperty) 'Sun' }
                [void]$g.Children.Add($e)
                $tb = New-Object System.Windows.Controls.TextBlock -Property @{ Text = $it.Label; FontSize = 13; TextTrimming = 'CharacterEllipsis' }
                [System.Windows.Controls.Grid]::SetColumn($tb, 1)
                [void]$g.Children.Add($tb)
                $ms = if ($it.Delay -gt 0) { "$($it.Delay) мс" } elseif ($it.Delay -eq 0) { [string][char]0x00D7 } else { '' }
                $dt = New-Object System.Windows.Controls.TextBlock -Property @{ Text = $ms; FontSize = 10; Opacity = 0.7; VerticalAlignment = 'Center'; Margin = '8,0,0,0' }
                $dt.FontFamily = $script:Win.Resources['FMono']
                [System.Windows.Controls.Grid]::SetColumn($dt, 2)
                [void]$g.Children.Add($dt)
                [void]$u.Servers.Items.Add((New-Object System.Windows.Controls.ListBoxItem -Property @{ Content = $g; ToolTip = $it.Name; Tag = $it.Name }))
            }
        }
        $idx = -1
        for ($i = 0; $i -lt $items.Count; $i++) { if ($items[$i].Name -eq $h.Now) { $idx = $i; break } }
        $u.Servers.SelectedIndex = $idx
        $u.Servers.Visibility = if ($items.Count) { 'Visible' } else { 'Collapsed' }
        $u.EmptyText.Visibility = if ($items.Count) { 'Collapsed' } else { 'Visible' }
        $u.EmptyText.Text = switch ($h.State) {
            'on' { 'В профиле Hiddify нет группы серверов.' }
            'off' { 'Hiddify запущен, но не подключён: подключись в нём, и серверы появятся здесь.' }
            'missing' { 'Hiddify не установлен: install.ps1 ставит его вместе с программами.' }
            default { 'Hiddify не запущен.' }
        }
        $u.PingLink.Text = if ($script:Op) { 'ПИНГ...' } else { 'ПИНГ' }
        $u.PingLink.Visibility = if ($on -and $items.Count) { 'Visible' } else { 'Collapsed' }
        $u.OpenBtn.IsEnabled = $h.State -ne 'missing'
        $u.ErrorText.Text = $script:Err
        $u.ErrorText.Visibility = if ($script:Err) { 'Visible' } else { 'Collapsed' }
    } finally { $script:Refreshing = $false }
}

function Update-All {
    Update-Hiddify
    if ($script:Win.IsVisible) { Update-Ui }
    Write-Status
}

function Set-WindowPosition {
    $w = $script:Win
    $pt = [System.Windows.Forms.Cursor]::Position
    $wa = [System.Windows.Forms.Screen]::FromPoint($pt).WorkingArea
    $src = [System.Windows.PresentationSource]::FromVisual($w)
    $m = if ($src) { $src.CompositionTarget.TransformFromDevice } else { [System.Windows.Media.Matrix]::Identity }
    $l = $wa.Left * $m.M11; $t = $wa.Top * $m.M22; $r = $wa.Right * $m.M11; $b = $wa.Bottom * $m.M22
    $cx = $pt.X * $m.M11; $cy = $pt.Y * $m.M22
    $ww = $w.ActualWidth; $wh = $w.ActualHeight   # (PowerShell names ignore case: not $W / $H next to $w)
    $w.Left = [Math]::Max($l + 12, [Math]::Min($cx - $ww / 2, $r - $ww - 12))
    $w.Top = if ($cy -lt ($t + $b) / 2) { $t + 10 } else { $b - $wh - 10 }   # under the bar, or above the taskbar
}

function Show-VpnWindow {
    Update-Palette
    Update-Hiddify
    Update-Ui
    $w = $script:Win
    $w.Opacity = 0
    $w.Show()
    $w.UpdateLayout()
    Set-WindowPosition
    $w.Opacity = 1
    [Ryoku.VpnUi]::Activate((New-Object System.Windows.Interop.WindowInteropHelper $w).Handle)
    [void]$w.Activate()
}
function Hide-VpnWindow { if ($script:Win.IsVisible) { $script:Win.Hide(); $script:HiddenAt = Get-Date } }
# a click on the bar widget first deactivates the open window (which hides it): that click means "close"
function Switch-VpnWindow([int]$GuardMs = 1200) {
    if ($script:Win.IsVisible) { Hide-VpnWindow; return }
    if (((Get-Date) - $script:HiddenAt).TotalMilliseconds -lt $GuardMs) { return }
    Show-VpnWindow
}

$ui.OpenBtn.Add_Click({ Hide-VpnWindow; Open-Hiddify })
$ui.Servers.Add_SelectionChanged({
    if ($script:Refreshing) { return }
    $it = $script:Ui.Servers.SelectedItem
    if (-not $it -or "$($it.Tag)" -eq $script:H.Now) { return }
    Select-Server "$($it.Tag)"
})
$ui.PingLink.Add_MouseLeftButtonUp({ Start-Ping })
$ui.PingLink.Add_MouseEnter({ Set-Res $script:Ui.PingLink ([System.Windows.Controls.TextBlock]::ForegroundProperty) 'Ink' })
$ui.PingLink.Add_MouseLeave({ Set-Res $script:Ui.PingLink ([System.Windows.Controls.TextBlock]::ForegroundProperty) 'InkFaint' })
$script:Win.Add_KeyDown({ if ($_.Key -eq 'Escape') { Hide-VpnWindow } })
$script:Win.Add_Deactivated({ Hide-VpnWindow })

function Stop-Agent {
    try { $script:Timer.Stop() } catch { }
    try { Write-OffStatus } catch { }
    Write-VpnLog 'agent: exit'
    $script:Win.Dispatcher.InvokeShutdown()
}

function Invoke-AgentCommand([string]$Cmd) {
    switch ($Cmd) {
        'window' { Switch-VpnWindow }
        'show' { if (-not $script:Win.IsVisible) { Show-VpnWindow } }
        'open' { Hide-VpnWindow; Open-Hiddify }
        'ping' { Start-Ping }
        'exit' { Stop-Agent }
    }
}

# ===================================================================== the loop
$script:Timer = [System.Windows.Threading.DispatcherTimer]::new()
$script:Timer.Interval = [TimeSpan]::FromMilliseconds(250)
$script:Timer.Add_Tick({
    try {
        $script:Tick++
        if (Test-Path -LiteralPath $CmdFile) {
            $age = ((Get-Date) - (Get-Item -LiteralPath $CmdFile).LastWriteTime).TotalSeconds
            $cmd = "$(Get-Content -LiteralPath $CmdFile -Raw -ErrorAction SilentlyContinue)".Trim()
            Remove-Item -LiteralPath $CmdFile -ErrorAction SilentlyContinue
            if ($cmd -and $age -lt 30) { Invoke-AgentCommand $cmd }
        }
        if ($script:Op) { Complete-Ping }
        if ($script:Tick % 8 -eq 0) { Update-All }   # every 2 s: what Hiddify is doing
        if ($script:Tick % 12 -eq 0) {   # new wallpaper -> new palette for the window
            $cp = Join-Path $State 'colors.json'
            $stamp = if (Test-Path -LiteralPath $cp) { (Get-Item -LiteralPath $cp).LastWriteTimeUtc } else { $null }
            if ($stamp -ne $script:ColorsStamp) { $script:ColorsStamp = $stamp; Update-Palette }
        }
    } catch { Write-VpnLog "tick: $($_.Exception.Message)" }
})

Write-VpnLog 'agent: start'
[Microsoft.Win32.SystemEvents]::add_SessionEnding({ try { Write-OffStatus } catch { } })
Update-All
$script:Timer.Start()
[System.Windows.Threading.Dispatcher]::Run()
$script:Mutex.ReleaseMutex()
