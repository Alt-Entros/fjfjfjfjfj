<#
.SYNOPSIS
  Ryoku for Windows - game mode: pauses GlazeWM hotkeys while a game is in front.

.DESCRIPTION
  GlazeWM grabs Alt+Q/W/E/R/F/... globally. In League of Legends Alt+ability is
  self-cast, and other games use Alt combos too. This watcher looks at the
  foreground window every ~0.7 s; when it belongs to a game (games.txt, games found
  in Steam/Riot/Epic folders, or a game-engine window class) it runs
  `glazewm command wm-toggle-pause`, and un-pauses when you leave the game.
  Alt+Shift+P still works while paused, to toggle by hand.

.PARAMETER Autostart        Start hidden at logon (and start now).
.PARAMETER RemoveAutostart  Remove that and stop the running watcher.
.PARAMETER Interval         Poll interval in milliseconds (default 700).
#>
[CmdletBinding()]
param(
    [switch]$Autostart,
    [switch]$RemoveAutostart,
    [int]$Interval = 700
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path (Split-Path $PSScriptRoot)   # modules\game-mode -> the rice
$RunKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$RunName = 'RyokuGameMode'
. (Join-Path $Root 'lib\state.ps1')
$Cache = Join-Path (Get-RyokuStateDir) 'games.detected.txt'

if ($Autostart -or $RemoveAutostart) {
    . (Join-Path $Root 'lib\autostart.ps1')
    Remove-RyokuRunEntry $RunName
    Unregister-RyokuTask 'Ryoku Game Mode' '*game-mode.ps1*'
    if ($Autostart) {
        Register-RyokuTask 'Ryoku Game Mode' $PSCommandPath
        Start-RyokuTask 'Ryoku Game Mode'
        Write-Host 'Game mode registered as task "Ryoku Game Mode" (at logon, hidden, auto-restart) and started.' -ForegroundColor Green
    } else {
        Write-Host 'Game mode autostart removed, watcher stopped.' -ForegroundColor Green
    }
    return
}

# one instance only
$mutex = New-Object System.Threading.Mutex($false, 'Local\RyokuGameMode')
if (-not $mutex.WaitOne(0)) { Write-Host 'Game mode is already running.'; return }

Add-Type -Name Fg -Namespace Ryoku -MemberDefinition @'
[DllImport("user32.dll")] public static extern System.IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(System.IntPtr hWnd, out uint pid);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(System.IntPtr hWnd, System.Text.StringBuilder s, int n);
'@

$cli = 'C:\Program Files\glzr.io\GlazeWM\cli\glazewm.exe'
if (-not (Test-Path $cli)) { $cli = (Get-Command glazewm -ErrorAction SilentlyContinue).Source }
if (-not $cli) { throw 'GlazeWM CLI not found.' }

function Write-Log([string]$m) { Write-Host ("[{0:HH:mm:ss}] {1}" -f (Get-Date), $m) }

function Get-GlazePaused {
    # $null = GlazeWM not running
    $out = & $cli query paused 2>$null | Out-String
    if ($LASTEXITCODE -ne 0) { return $null }
    # GlazeWM 3.x answers {"clientMessage":"query paused","data":false,...}; older builds used {"paused":...}
    $m = [regex]::Match($out, '"(?:data|paused)"\s*:\s*(true|false)')
    if (-not $m.Success) { return $null }
    return $m.Groups[1].Value -eq 'true'
}

$procs = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
$classes = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
$cacheStamp = [datetime]::MinValue
function Update-GameList {
    if (-not (Test-Path -LiteralPath $Cache)) {
        . (Join-Path $Root 'lib\games.ps1')
        $g = Get-RyokuGames $Root
        $procs.Clear(); $classes.Clear()
        $g.Processes | ForEach-Object { [void]$procs.Add($_) }
        $g.Classes | ForEach-Object { [void]$classes.Add($_) }
        return
    }
    $t = (Get-Item -LiteralPath $Cache).LastWriteTimeUtc
    if ($t -eq $script:cacheStamp) { return }
    $script:cacheStamp = $t
    $procs.Clear(); $classes.Clear()
    foreach ($l in Get-Content -LiteralPath $Cache -Encoding UTF8) {
        if ($l.StartsWith('p:')) { [void]$procs.Add($l.Substring(2)) }
        elseif ($l.StartsWith('c:')) { [void]$classes.Add($l.Substring(2)) }
    }
    Write-Log "game list: $($procs.Count) processes, $($classes.Count) window classes"
}

$pausedByUs = $false
$lastGame = ''
$checkedHwnd = [IntPtr]::Zero
$sb = New-Object System.Text.StringBuilder 256
$tick = 0
Write-Log 'Game mode running.'

while ($true) {
    try {
        if ($tick % 20 -eq 0) { Update-GameList }
        $tick++

        $h = [Ryoku.Fg]::GetForegroundWindow()
        $game = ''
        if ($h -ne [IntPtr]::Zero) {
            $fpid = [uint32]0
            [void][Ryoku.Fg]::GetWindowThreadProcessId($h, [ref]$fpid)
            $name = ''
            try { $name = (Get-Process -Id $fpid -ErrorAction Stop).ProcessName } catch { }
            [void]$sb.Clear(); [void][Ryoku.Fg]::GetClassName($h, $sb, 256)
            if ($name -and $procs.Contains($name)) { $game = $name }
            elseif ($classes.Contains($sb.ToString())) { $game = "$name [$($sb.ToString())]" }
        }

        if ($game -and -not $pausedByUs) {
            # ask GlazeWM once per game window, not every tick (it may be off or paused by hand)
            if ($h -ne $checkedHwnd) {
                $checkedHwnd = $h
                $p = Get-GlazePaused
                if ($p -eq $false) {
                    & $cli command wm-toggle-pause 2>$null | Out-Null
                    $pausedByUs = $true
                    Write-Log "paused GlazeWM for $game"
                }
                $lastGame = $game
            }
        } elseif (-not $game) {
            $checkedHwnd = [IntPtr]::Zero
        }
        if (-not $game -and $pausedByUs) {
            $p = Get-GlazePaused
            if ($p -eq $true) {
                & $cli command wm-toggle-pause 2>$null | Out-Null
                Write-Log "resumed GlazeWM (left $lastGame)"
            }
            $pausedByUs = $false
        }
    } catch {
        Write-Log "skip: $($_.Exception.Message)"
    }
    Start-Sleep -Milliseconds $Interval
}
