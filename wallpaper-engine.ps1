<#
.SYNOPSIS
  Ryoku for Windows - Wallpaper Engine bridge (like Ryoku's ryogami + matugen).

.DESCRIPTION
  Reads the wallpaper Wallpaper Engine is showing, takes its preview image
  (animated GIFs are sampled over several frames) and retints every Ryoku
  config through apply.ps1. Can also list / switch WE wallpapers and run as a
  small background watcher that follows every wallpaper change.

.PARAMETER Monitor   Which WE monitor drives the palette (default 0 = Monitor0).
.PARAMETER List      List installed wallpapers (workshop + your own projects).
.PARAMETER Set       Switch WE to a wallpaper: workshop id, part of the title, or a path.
.PARAMETER Random    Switch WE to a random installed wallpaper.
.PARAMETER Watch     Keep running and re-apply whenever the wallpaper changes
                     (Wallpaper Engine while it runs, otherwise the Windows desktop wallpaper).
.PARAMETER Interval  Watch poll interval in seconds (default 3).
.PARAMETER Autostart Register the watcher to start hidden at logon.
.PARAMETER RemoveAutostart  Remove that logon entry.
.PARAMETER Force     Re-apply even if the wallpaper did not change.
.PARAMETER WEPath    Wallpaper Engine folder, if auto-detect fails.

.EXAMPLE
  .\wallpaper-engine.ps1                    # palette from the current WE wallpaper
  .\wallpaper-engine.ps1 -List
  .\wallpaper-engine.ps1 -Set 3459506773
  .\wallpaper-engine.ps1 -Set "Dark Queen"
  .\wallpaper-engine.ps1 -Random
  .\wallpaper-engine.ps1 -Watch
  .\wallpaper-engine.ps1 -Autostart
#>
[CmdletBinding(DefaultParameterSetName = 'Apply')]
param(
    # -1 = auto (watch: follow whichever monitor changed last; other commands: Monitor0)
    [int]$Monitor = -1,
    [Parameter(ParameterSetName = 'List')][switch]$List,
    [Parameter(ParameterSetName = 'Set')][string]$Set,
    [Parameter(ParameterSetName = 'Random')][switch]$Random,
    [Parameter(ParameterSetName = 'Watch')][switch]$Watch,
    [Parameter(ParameterSetName = 'Watch')][int]$Interval = 3,
    [Parameter(ParameterSetName = 'Autostart')][switch]$Autostart,
    [Parameter(ParameterSetName = 'RemoveAutostart')][switch]$RemoveAutostart,
    [switch]$Force,
    [string]$WEPath,
    # Preview only: render configs into this folder (passed to apply.ps1), touch nothing else.
    [string]$OutDir
)

$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
. (Join-Path $Root 'lib\state.ps1')
$State = Get-RyokuStateDir
$StatePath = Join-Path $State '.wallpaper-engine-state'
$WEAppId = '431960'
$RunKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$RunName = 'RyokuWallpaperEngine'

$LogPath = Join-Path $State 'wallpaper-engine.log'
function Write-Log([string]$msg, [string]$color = 'Gray') {
    $line = "[{0:yyyy-MM-dd HH:mm:ss}] {1}" -f (Get-Date), $msg
    Write-Host $line -ForegroundColor $color
    if ($Watch) {
        try {
            if ((Test-Path -LiteralPath $LogPath) -and (Get-Item -LiteralPath $LogPath).Length -gt 512KB) { Remove-Item -LiteralPath $LogPath }
            [IO.File]::AppendAllText($LogPath, $line + [Environment]::NewLine)
        } catch { }
    }
}

# ----------------------------------------------------------------- discovery
function Get-SteamLibraries {
    $libs = New-Object System.Collections.Generic.List[string]
    $steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if ($steam) {
        $libs.Add(($steam -replace '/', '\'))
        $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
        if (Test-Path -LiteralPath $vdf) {
            foreach ($m in [regex]::Matches((Get-Content -LiteralPath $vdf -Raw), '"path"\s+"([^"]+)"')) {
                $libs.Add(($m.Groups[1].Value -replace '\\\\', '\'))
            }
        }
    }
    foreach ($d in @("${env:ProgramFiles(x86)}\Steam", "$env:ProgramFiles\Steam")) { $libs.Add($d) }
    # Steam writes the same library in different letter case (registry vs vdf) - dedupe case-insensitively.
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($l in $libs) {
        if (-not $l -or -not (Test-Path -LiteralPath $l)) { continue }
        $full = (Resolve-Path -LiteralPath $l).Path.TrimEnd('\')
        if ($seen.Add($full)) { $full }
    }
}

function Get-WEInfo {
    $libs = @(Get-SteamLibraries)
    $dir = $WEPath
    if (-not $dir) {
        foreach ($l in $libs) {
            $c = Join-Path $l 'steamapps\common\wallpaper_engine'
            if (Test-Path -LiteralPath (Join-Path $c 'config.json')) { $dir = $c; break }
        }
    }
    if (-not $dir -or -not (Test-Path -LiteralPath (Join-Path $dir 'config.json'))) {
        throw 'Wallpaper Engine not found. Pass -WEPath "<...>\steamapps\common\wallpaper_engine".'
    }
    $exe = Join-Path $dir 'wallpaper64.exe'
    if (-not (Test-Path -LiteralPath $exe)) { $exe = Join-Path $dir 'wallpaper32.exe' }

    $content = @()
    foreach ($l in $libs) {
        $w = Join-Path $l "steamapps\workshop\content\$WEAppId"
        if (Test-Path -LiteralPath $w) { $content += $w }
    }
    foreach ($sub in 'projects\myprojects', 'projects\defaultprojects') {
        $p = Join-Path $dir $sub
        if (Test-Path -LiteralPath $p) { $content += $p }
    }
    return [pscustomobject]@{ Dir = $dir; Config = (Join-Path $dir 'config.json'); Exe = $exe; Content = $content }
}

# A selected "file" can be project.json, scene.pkg, a video... -> the project folder
function Resolve-Project([string]$file) {
    if (-not $file) { return $null }
    $file = $file -replace '/', '\'
    $dir = $file
    if (-not (Test-Path -LiteralPath $file -PathType Container)) { $dir = [IO.Path]::GetDirectoryName($file) }
    $pj = Join-Path $dir 'project.json'
    if (-not (Test-Path -LiteralPath $pj)) { return $null }

    $p = $null
    try { $p = Get-Content -LiteralPath $pj -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }
    $preview = $null
    if ($p -and $p.preview) {
        $c = Join-Path $dir $p.preview
        if (Test-Path -LiteralPath $c) { $preview = $c }
    }
    if (-not $preview) {
        $preview = Get-ChildItem -LiteralPath $dir -File |
            Where-Object { $_.Extension -in '.gif', '.jpg', '.jpeg', '.png', '.bmp' } |
            Sort-Object @{ e = { $_.BaseName -ne 'preview' } }, Length -Descending |
            Select-Object -First 1 -ExpandProperty FullName
    }
    $title = [IO.Path]::GetFileName($dir)
    $type = ''
    if ($p) { if ($p.title) { $title = $p.title }; if ($p.type) { $type = "$($p.type)".ToLower() } }
    return [pscustomobject]@{
        Id = [IO.Path]::GetFileName($dir); Title = $title; Type = $type
        Dir = $dir; ProjectJson = $pj; Preview = $preview
    }
}

# All monitors at once: ordered map "Monitor0" -> selected file (playlist: its first item)
function Get-Selections($we) {
    $raw = [IO.File]::ReadAllText($we.Config, [Text.Encoding]::UTF8)
    $map = [ordered]@{}
    try {
        $cfg = $raw | ConvertFrom-Json
        # config.json: { "<windows user>": { "general": { "wallpaperconfig": { "selectedwallpapers": { "Monitor0": {...} } } } } }
        $users = @($cfg.PSObject.Properties | Where-Object { $_.Value -and $_.Value.general -and $_.Value.general.wallpaperconfig })
        $user = $users | Where-Object { $_.Name -eq $env:USERNAME } | Select-Object -First 1
        if (-not $user) { $user = $users | Select-Object -First 1 }
        $sel = $null
        if ($user) { $sel = $user.Value.general.wallpaperconfig.selectedwallpapers }
        if ($sel) {
            foreach ($p in $sel.PSObject.Properties) {
                $file = $p.Value.file
                # Playlist: WE does not record which item is showing, so use the first one.
                if (-not $file -and $p.Value.playlist -and $p.Value.playlist.items) { $file = @($p.Value.playlist.items)[0] }
                if ($file) { $map[$p.Name] = "$file" }
            }
            return $map
        }
    } catch {
        Write-Log "config.json did not parse as JSON ($($_.Exception.Message)); using text fallback" 'DarkYellow'
    }
    $sect = [regex]::Match($raw, '"wallpaperconfig"\s*:\s*\{.*?"selectedwallpapers"\s*:\s*\{(.*?)\}\s*\}', 'Singleline')
    foreach ($m in [regex]::Matches($sect.Groups[1].Value, '"(Monitor\d+)"\s*:\s*\{\s*"file"\s*:\s*"([^"]+)"')) {
        $map[$m.Groups[1].Value] = $m.Groups[2].Value
    }
    return $map
}

# $mon < 0 = auto: the monitor from $prefer, else Monitor0, else the first one
function Get-CurrentWallpaper($we, [int]$mon = $Monitor, [string]$prefer) {
    $map = Get-Selections $we
    if ($map.Count -eq 0) { return $null }
    $key = if ($prefer -and $map.Contains($prefer)) { $prefer } elseif ($mon -ge 0) { "Monitor$mon" } else { 'Monitor0' }
    $file = $map[$key]
    if (-not $file) { $file = @($map.Values)[0] }
    return Resolve-Project $file
}

function Get-InstalledWallpapers($we) {
    foreach ($c in $we.Content) {
        Get-ChildItem -LiteralPath $c -Directory | ForEach-Object {
            $p = Resolve-Project $_.FullName
            if ($p) { $p }
        }
    }
}

# --------------------------------------------------------------------- apply
function Invoke-Palette($wp, [switch]$Always) {
    if (-not $wp) { Write-Log 'No wallpaper found for this monitor.' 'Yellow'; return }
    if (-not $wp.Preview) { Write-Log "'$($wp.Title)' has no preview image - palette unchanged." 'Yellow'; return }
    $last = ''
    if (Test-Path -LiteralPath $StatePath) { $last = (Get-Content -LiteralPath $StatePath -Raw).Trim() }
    if (-not $Always -and $last -eq $wp.ProjectJson) { Write-Log "Already themed for '$($wp.Title)'." 'DarkGray'; return }

    Write-Log "Wallpaper  $($wp.Title)  [$($wp.Type)]" 'Red'
    if ($OutDir) { & (Join-Path $Root 'apply.ps1') -PaletteImage $wp.Preview -OutDir $OutDir; return }
    & (Join-Path $Root 'apply.ps1') -PaletteImage $wp.Preview
    Set-Content -LiteralPath $StatePath -Value $wp.ProjectJson -Encoding UTF8
}

function Set-WEWallpaper($we, $wp) {
    if (-not (Test-Path -LiteralPath $we.Exe)) { throw "Wallpaper Engine executable not found in $($we.Dir)" }
    $mon = [Math]::Max(0, $Monitor)
    Write-Log "Switching Monitor$mon to '$($wp.Title)'"
    & $we.Exe -control openWallpaper -file $wp.ProjectJson -monitor $mon
    Start-Sleep -Milliseconds 800
    Invoke-Palette $wp -Always
}

# ------------------------------------------------- Windows desktop wallpaper
# Used whenever Wallpaper Engine is not running. TranscodedWallpaper is the JPEG Windows keeps of
# whatever is on the desktop (also for webp/heic, slideshows and Spotlight), so it always decodes.
function Test-WERunning { [bool](Get-Process -Name wallpaper64, wallpaper32 -ErrorAction SilentlyContinue) }

function Get-WindowsWallpaper {
    $path = (Get-ItemProperty 'HKCU:\Control Panel\Desktop' -ErrorAction SilentlyContinue).WallPaper
    if (-not $path) { return $null }     # solid colour background
    $tw = Join-Path $env:APPDATA 'Microsoft\Windows\Themes\TranscodedWallpaper'
    $img = if (Test-Path -LiteralPath $tw) { $tw } elseif (Test-Path -LiteralPath $path) { $path } else { $null }
    if (-not $img) { return $null }
    $t = (Get-Item -LiteralPath $img).LastWriteTimeUtc.Ticks
    return [pscustomobject]@{ Path = $path; Image = $img; Key = "win:$path|$t"; Title = [IO.Path]::GetFileName($path) }
}

function Invoke-WindowsPalette($w, [switch]$Always) {
    if (-not $w) { Write-Log 'Windows wallpaper is a solid colour / not found - palette unchanged.' 'DarkGray'; return }
    $last = ''
    if (Test-Path -LiteralPath $StatePath) { $last = (Get-Content -LiteralPath $StatePath -Raw).Trim() }
    if (-not $Always -and $last -eq $w.Key) { Write-Log "Already themed for desktop '$($w.Title)'." 'DarkGray'; return }
    # copy first: Windows may rewrite the file while we read it
    $copy = Join-Path $State 'desktop-wallpaper.img'
    New-Item -ItemType Directory -Force (Split-Path $copy) | Out-Null
    Copy-Item -LiteralPath $w.Image -Destination $copy -Force
    Write-Log "Desktop wallpaper  $($w.Path)" 'Red'
    if ($OutDir) { & (Join-Path $Root 'apply.ps1') -PaletteImage $copy -OutDir $OutDir; return }
    & (Join-Path $Root 'apply.ps1') -PaletteImage $copy
    Set-Content -LiteralPath $StatePath -Value $w.Key -Encoding UTF8
}

# ----------------------------------------------------------------------- main
$we = $null
try { $we = Get-WEInfo } catch { if (-not $Watch) { throw }; Write-Log "$($_.Exception.Message) - following the Windows wallpaper only" 'DarkYellow' }

switch ($PSCmdlet.ParameterSetName) {
    'List' {
        $cur = Get-CurrentWallpaper $we
        Get-InstalledWallpapers $we | Sort-Object Title | ForEach-Object {
            $mark = ' '
            if ($cur -and $_.ProjectJson -eq $cur.ProjectJson) { $mark = '*' }
            [pscustomobject]@{ ' ' = $mark; Id = $_.Id; Type = $_.Type; Title = $_.Title }
        } | Format-Table -AutoSize
    }
    'Set' {
        $all = @(Get-InstalledWallpapers $we)
        $wp = $null
        if (Test-Path -LiteralPath $Set) { $wp = Resolve-Project (Resolve-Path -LiteralPath $Set).Path }
        if (-not $wp) { $wp = $all | Where-Object { $_.Id -eq $Set } | Select-Object -First 1 }
        if (-not $wp) {
            $hits = @($all | Where-Object { $_.Title -like "*$Set*" })
            if ($hits.Count -gt 1) {
                Write-Log "Several wallpapers match '$Set':" 'Yellow'
                $hits | ForEach-Object { Write-Host "   $($_.Id)  $($_.Title)" }
                return
            }
            $wp = $hits | Select-Object -First 1
        }
        if (-not $wp) { throw "No installed wallpaper matches '$Set'. Try -List." }
        Set-WEWallpaper $we $wp
    }
    'Random' {
        $cur = Get-CurrentWallpaper $we
        $pool = @(Get-InstalledWallpapers $we | Where-Object { $_.Preview -and (-not $cur -or $_.ProjectJson -ne $cur.ProjectJson) })
        if (-not $pool) { throw 'No other wallpapers installed.' }
        Set-WEWallpaper $we ($pool | Get-Random)
    }
    'Watch' {
        $mode = if ($Monitor -ge 0) { "Monitor$Monitor" } else { 'all monitors (last changed wins)' }
        Write-Log "Watching wallpapers every ${Interval}s: Wallpaper Engine ($mode) while it runs, else the Windows desktop."
        $stamp = [datetime]::MinValue
        $prev = $null
        $source = ''
        $winKey = ''
        trap { Write-Log "watcher crashed: $($_.Exception.Message)" 'Red'; exit 1 }
        while ($true) {
            try {
                if ($we -and (Test-WERunning)) {
                    if ($source -ne 'we') {
                        Write-Log 'Wallpaper Engine is running - following it'
                        $source = 'we'; $stamp = [datetime]::MinValue; $prev = $null
                    }
                    $t = (Get-Item -LiteralPath $we.Config).LastWriteTimeUtc
                    if ($t -ne $stamp) {
                        $map = Get-Selections $we
                        if ($map.Count -eq 0) { throw 'no selected wallpapers in config.json (yet)' }
                        $stamp = $t
                        if ($null -eq $prev) {
                            # first look: theme for the chosen / first monitor unless already done
                            $target = if ($Monitor -ge 0) { "Monitor$Monitor" } else { 'Monitor0' }
                            if (-not $map.Contains($target)) { $target = @($map.Keys)[0] }
                            Invoke-Palette (Resolve-Project $map[$target]) -Always:$Force
                        } else {
                            $changed = @($map.Keys | Where-Object { "$($prev[$_])" -ne "$($map[$_])" })
                            if ($Monitor -ge 0) { $changed = @($changed | Where-Object { $_ -eq "Monitor$Monitor" }) }
                            if ($changed.Count -gt 0) {
                                Write-Log "$($changed[0]) changed"
                                Invoke-Palette (Resolve-Project $map[$changed[0]]) -Always
                            }
                        }
                        $prev = $map
                    }
                } else {
                    if ($source -ne 'win') {
                        Write-Log 'Wallpaper Engine is not running - following the Windows wallpaper'
                        $source = 'win'; $winKey = ''
                    }
                    $w = Get-WindowsWallpaper
                    $k = if ($w) { $w.Key } else { 'none' }
                    if ($k -ne $winKey) {
                        $winKey = $k
                        Invoke-WindowsPalette $w -Always:$Force
                    }
                }
            } catch {
                # WE rewrites config.json in place; a half-written file just gets retried next tick.
                Write-Log "skip: $($_.Exception.Message)" 'DarkGray'
            }
            Start-Sleep -Seconds $Interval
        }
    }
    'Autostart' {
        . (Join-Path $Root 'lib\autostart.ps1')
        Remove-RyokuRunEntry $RunName
        Unregister-RyokuTask 'Ryoku Wallpaper' '*wallpaper-engine.ps1*-Watch*'
        Register-RyokuTask 'Ryoku Wallpaper' $PSCommandPath "-Watch -Monitor $Monitor"
        Start-RyokuTask 'Ryoku Wallpaper'
        Write-Log 'Watcher registered as task "Ryoku Wallpaper" (at logon, hidden, auto-restart) and started.' 'Green'
    }
    'RemoveAutostart' {
        . (Join-Path $Root 'lib\autostart.ps1')
        Remove-RyokuRunEntry $RunName
        Unregister-RyokuTask 'Ryoku Wallpaper' '*wallpaper-engine.ps1*-Watch*'
        Write-Log 'Autostart removed, watcher stopped.' 'Green'
    }
    default {
        if ($we -and (Test-WERunning)) { Invoke-Palette (Get-CurrentWallpaper $we) -Always:$Force }
        else { Write-Log 'Wallpaper Engine is not running - using the Windows wallpaper'; Invoke-WindowsPalette (Get-WindowsWallpaper) -Always:$Force }
    }
}
