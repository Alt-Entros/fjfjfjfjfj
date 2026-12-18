<#
.SYNOPSIS
  ryomat - the colour generator of "Ryoku for Windows" (a matugen alternative).

.DESCRIPTION
  Takes a wallpaper (or a colour), quantises it, picks seed colours, builds tonal
  palettes and a full Material 3 scheme + Ryoku "paper & ink" tokens + ANSI 16,
  then renders every template in ryomat.json and runs their post hooks.
  It also retints Windows itself: the accent colour (Start, taskbar, Settings,
  PowerToys Run / Command Palette, Explorer highlights) follows the wallpaper.

  Commands (like matugen):
    image <file>     scheme from a jpg/png/bmp/gif (animated GIFs: several frames)
    color <#hex>     scheme from one colour
    signature        the fixed Ryoku palette: black paper, bone ink, red sun
    apply            re-render templates from the last scheme (default)
    show             print the last scheme
    restore-system   put the original Windows accent back

.PARAMETER Type          ryoku (default) | tonal-spot | vivid | fidelity | monochrome
.PARAMETER Mode          dark (default) | light
.PARAMETER Index         which seed colour to use (0 = best; see the list printed by 'image')
.PARAMETER SetWallpaper  with 'image': also set the file as the Windows wallpaper
.PARAMETER OutDir        render templates into this folder only; no system changes, no cache
.PARAMETER NoSystem      skip Windows accent / Command Palette
.PARAMETER DryRun        compute and print, write nothing

.EXAMPLE
  .\ryomat.ps1 image "$HOME\Pictures\Wallpapers\forest.jpg"
  .\ryomat.ps1 image .\wall.png -Type vivid -Index 1
  .\ryomat.ps1 color '#7aa2f7' -Mode light
  .\ryomat.ps1 signature
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet('image', 'color', 'signature', 'apply', 'show', 'restore-system')]
    [string]$Command = 'apply',
    [Parameter(Position = 1)][string]$Source,
    [ValidateSet('ryoku', 'tonal-spot', 'vivid', 'fidelity', 'monochrome')][string]$Type,
    [ValidateSet('dark', 'light')][string]$Mode,
    [int]$Index = 0,
    [switch]$SetWallpaper,
    [string]$OutDir,
    [switch]$NoSystem,
    [switch]$DryRun
)

# The engine (lib\Ryomat.cs, System.Drawing) is compiled for Windows PowerShell 5.1.
# Started from PowerShell 7 (pwsh), hand the same command over to powershell.exe.
if ($PSVersionTable.PSEdition -eq 'Core') {
    $fwd = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath, $Command)
    if ($Source) { $fwd += $Source }
    foreach ($n in 'Type', 'Mode', 'OutDir') { if ($PSBoundParameters.ContainsKey($n)) { $fwd += "-$n", $PSBoundParameters[$n] } }
    if ($PSBoundParameters.ContainsKey('Index')) { $fwd += '-Index', $Index }
    foreach ($n in 'SetWallpaper', 'NoSystem', 'DryRun') { if ($PSBoundParameters[$n]) { $fwd += "-$n" } }
    & powershell.exe @fwd
    exit $LASTEXITCODE
}

$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
. (Join-Path $Root 'lib\state.ps1')
$CacheDir = Get-RyokuStateDir   # %LOCALAPPDATA%\Ryoku; ryomat.json can say %RYOKU_STATE%
$CachePath = Join-Path $CacheDir 'colors.json'
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$E = [char]27
$Vt = $Host.UI.SupportsVirtualTerminal -or $env:WT_SESSION

. (Join-Path $Root 'lib\system.ps1')
. (Join-Path $Root 'lib\games.ps1')
. (Join-Path $Root 'lib\settings-store.ps1')   # {{settings.*}} tokens from settings.json (Ryoku Settings)

$Config = Get-Content -LiteralPath (Join-Path $Root 'ryomat.json') -Raw -Encoding UTF8 | ConvertFrom-Json
if (-not $Type) { $Type = if ($Config.type) { $Config.type } else { 'ryoku' } }
if (-not $Mode) { $Mode = if ($Config.mode) { $Config.mode } else { 'dark' } }

# --------------------------------------------------------------- engine
if (-not ('Ryomat.Engine' -as [type])) {
    Add-Type -TypeDefinition ([IO.File]::ReadAllText((Join-Path $Root 'lib\Ryomat.cs'))) -ReferencedAssemblies System.Drawing -Language CSharp
}

function Resolve-RyokuPath([string]$p) {
    $p = [Environment]::ExpandEnvironmentVariables($p) -replace '/', '\'
    if ($p -like '~*') { $p = $HOME + $p.Substring(1) }
    if (-not [IO.Path]::IsPathRooted($p)) { $p = Join-Path $Root $p }
    return $p
}

function Write-Swatch([string]$label, [string]$hex) {
    $h = $hex.TrimStart('#')
    $r = [Convert]::ToInt32($h.Substring(0, 2), 16); $g = [Convert]::ToInt32($h.Substring(2, 2), 16); $b = [Convert]::ToInt32($h.Substring(4, 2), 16)
    if ($Vt) { Write-Host ("  $E[48;2;{0};{1};{2}m      $E[0m  {3,-26} {4}" -f $r, $g, $b, $label, $hex) }
    else { Write-Host ("  {0,-26} {1}" -f $label, $hex) }
}

function ConvertTo-SchemeObject($scheme, [string]$image, $seeds) {
    $colors = [ordered]@{}
    foreach ($k in ($scheme.Colors.Keys | Sort-Object)) { $colors[$k] = $scheme.Colors[$k] }
    $pal = [ordered]@{}
    foreach ($k in $scheme.Palettes.Keys) {
        $tp = $scheme.Palettes[$k]; $tones = [ordered]@{}
        foreach ($t in 0, 5, 10, 15, 20, 25, 30, 35, 40, 50, 60, 70, 80, 90, 95, 98, 99, 100) { $tones["$t"] = $tp.Tone($t) }
        $pal[$k] = [ordered]@{ hue = [math]::Round($tp.Hue, 2); chroma = [math]::Round($tp.Chroma, 4); tones = $tones }
    }
    return [ordered]@{
        generator = 'ryomat'; type = $scheme.Type; mode = $scheme.Mode; image = $image
        source_color = $scheme.Colors['source_color']; monochrome = $scheme.Monochrome
        seeds = @($seeds | ForEach-Object { [ordered]@{ hex = $_.Hex; share = [math]::Round($_.Share, 4); score = [math]::Round($_.Score, 2) } })
        colors = $colors; palettes = $pal
    }
}

# --------------------------------------------------------------- template engine
function Get-Rgb([string]$hex) {
    $h = $hex.TrimStart('#')
    return @([Convert]::ToInt32($h.Substring(0, 2), 16), [Convert]::ToInt32($h.Substring(2, 2), 16), [Convert]::ToInt32($h.Substring(4, 2), 16))
}
function Format-Color([string]$hex, [string]$fmt) {
    $c = Get-Rgb $hex; $s = $hex.TrimStart('#').ToLower()
    if ($fmt -match '^rgba\(([\d.]+)\)$') { return "rgba($($c -join ', '), $($Matches[1]))" }
    if ($fmt -match '^hexa\(([0-9a-fA-F]{2})\)$') { return "#$s$($Matches[1].ToLower())" }
    switch ($fmt) {
        'hex' { return "#$s" }
        'strip' { return $s }
        'hex_stripped' { return $s }
        'rgb' { return ($c -join ', ') }
        'ansi' { return '38;2;' + ($c -join ';') }
        'argb' { return "#ff$s" }
        'abgr' { return ('0xff{0:x2}{1:x2}{2:x2}' -f $c[2], $c[1], $c[0]) }
        'r' { return "$($c[0])" }
        'g' { return "$($c[1])" }
        'b' { return "$($c[2])" }
    }
    throw "unknown colour format '$fmt'"
}

function Get-FlatTokens($scheme, $extra) {
    # flat legacy tokens: {{sun}} {{inkFaint}} {{paper_rgb}} {{sun_ansi}} ... (snake_case and camelCase)
    $flat = @{}
    foreach ($k in @($scheme.colors.Keys)) {
        $camel = [regex]::Replace($k, '_([a-z0-9])', { param($m) $m.Groups[1].Value.ToUpper() })
        foreach ($n in @($k, $camel) | Select-Object -Unique) {
            $flat[$n] = $scheme.colors[$k]
            $flat["${n}_rgb"] = Format-Color $scheme.colors[$k] 'rgb'
            $flat["${n}_ansi"] = Format-Color $scheme.colors[$k] 'ansi'
        }
    }
    foreach ($k in $extra.Keys) { $flat[$k] = $extra[$k] }
    return $flat
}

# {{colors.<role>[.default].<fmt>}}  {{palettes.<name>.<tone>.<fmt>}}  {{<flat token>}}
function Resolve-Token([string]$expr, $scheme, $flat) {
    $e = $expr.Trim()
    if ($e -match '^colors\.([a-z0-9_]+)(?:\.(?:default|dark|light))?\.(.+)$') {
        $role = $Matches[1]; $fmt = $Matches[2]
        if (-not $scheme.colors.Contains($role)) { throw "unknown colour role '$role'" }
        return Format-Color $scheme.colors[$role] $fmt
    }
    if ($e -match '^palettes\.([a-z_]+)\.(\d+)\.(.+)$') {
        $name = $Matches[1]; $tone = $Matches[2]; $fmt = $Matches[3]
        $p = $scheme.palettes[$name]; if (-not $p) { throw "unknown palette '$name'" }
        $hex = $p.tones["$tone"]
        if (-not $hex) { $hex = (New-Object Ryomat.TonalPalette([double]$p.hue, [double]$p.chroma)).Tone([double]$tone) }
        return Format-Color $hex $fmt
    }
    if ($flat.ContainsKey($e)) { return $flat[$e] }
    throw "unknown token '{{$e}}'"
}

function Invoke-Templates($scheme) {
    $games = Get-RyokuGames $Root
    $extra = @{
        gameProcessRegex = ConvertTo-RyokuRegex $games.Processes
        gameClassRegex = ConvertTo-RyokuRegex $games.Classes
        mode = $scheme.mode; type = $scheme.type; image = "$($scheme.image)"
        root = $Root   # this folder, for commands in templates (e.g. opening Ryoku Settings)
        state = $CacheDir   # this PC's state folder (status files the bar reads)
    }
    $st = Get-RyokuSettingsTokens
    foreach ($k in $st.Keys) { $extra[$k] = $st[$k] }
    if (-not $OutDir -and -not $DryRun) {
        $cache = @('# generated by ryomat - edit games.txt instead') + ($games.Processes | ForEach-Object { "p:$_" }) + ($games.Classes | ForEach-Object { "c:$_" })
        [IO.File]::WriteAllLines((Join-Path $CacheDir 'games.detected.txt'), $cache, $Utf8NoBom)
    }
    $flat = Get-FlatTokens $scheme $extra

    foreach ($t in $Config.templates) {
        $src = Resolve-RyokuPath $t.input
        $dst = Resolve-RyokuPath $t.output
        if ($OutDir) { $dst = Join-Path $OutDir ((($t.name -replace '[^\w.-]+', '_') + '-' + [IO.Path]::GetFileName($dst))) }
        elseif ($t.requires -and -not (Test-Path -LiteralPath (Resolve-RyokuPath $t.requires))) {
            Write-Host ("  -  {0,-18} skipped ({1} not found)" -f $t.name, (Resolve-RyokuPath $t.requires)) -ForegroundColor DarkGray
            continue
        }
        $text = [IO.File]::ReadAllText($src, [Text.Encoding]::UTF8)
        $text = [regex]::Replace($text, '\{\{([^{}]+)\}\}', { param($m) Resolve-Token $m.Groups[1].Value $scheme $flat })
        if ($DryRun) { Write-Host ("  ~  {0,-18} {1}" -f $t.name, $dst) -ForegroundColor DarkGray; continue }

        New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null
        if (Test-Path -LiteralPath $dst) {
            $old = [IO.File]::ReadAllText($dst, [Text.Encoding]::UTF8)
            if ($old -eq $text) { Write-Host ("  =  {0,-18} {1}" -f $t.name, $dst) -ForegroundColor DarkGray; continue }
            # a config that is not ours yet is kept once as .bak-<date> (the newest 3 stay); our own outputs are not
            $ours = $old -match 'Ryoku for Windows|ryomat' -or $dst.StartsWith($CacheDir + '\', [StringComparison]::OrdinalIgnoreCase)
            if (-not $ours) { Copy-Item -LiteralPath $dst "$dst.bak-$Stamp"; Remove-RyokuOldBackups $dst 3 }
        }
        [IO.File]::WriteAllText($dst, $text, $Utf8NoBom)
        Write-Host ("  +  {0,-18} {1}" -f $t.name, $dst) -ForegroundColor Green
        if ($t.post -and -not $OutDir) {
            try { & ([scriptblock]::Create($t.post)) } catch { Write-Host "     post hook failed: $($_.Exception.Message)" -ForegroundColor Yellow }
        }
    }
}

function Invoke-System($scheme) {
    if ($NoSystem -or $OutDir -or $DryRun) { return }
    $sys = $Config.system
    if ($sys.accent) {
        Set-RyokuAccent $scheme.colors ([bool]$sys.accentOnTitleBars)
        Write-Host ("  +  {0,-18} {1}" -f 'windows accent', $scheme.colors.accent) -ForegroundColor Green
    }
    if ($sys.cmdpal) { Set-RyokuCmdPal $sys.cmdpal $scheme.colors $scheme.image }
}

function Set-DesktopWallpaper([string]$path) {
    if (-not ('Ryoku.Wall' -as [type])) {
        Add-Type -Name Wall -Namespace Ryoku -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
public static extern int SystemParametersInfo(int uAction, int uParam, string lpvParam, int fuWinIni);
'@
    }
    Set-ItemProperty 'HKCU:\Control Panel\Desktop' -Name WallpaperStyle -Value '10'
    Set-ItemProperty 'HKCU:\Control Panel\Desktop' -Name TileWallpaper -Value '0'
    [void][Ryoku.Wall]::SystemParametersInfo(20, 0, $path, 3)
}

function Show-Scheme($s) {
    Write-Host ''
    Write-Host ("  ryomat  {0} / {1}  source {2}" -f $s.type, $s.mode, $s.source_color)
    if ($s.image) { Write-Host "  image   $($s.image)" -ForegroundColor DarkGray }
    Write-Host ''
    foreach ($k in 'paper', 'paper_lift', 'ink', 'ink_faint', 'sun', 'primary', 'secondary', 'tertiary', 'surface_container', 'outline') {
        Write-Swatch $k $s.colors[$k]
    }
    if ($Vt) {
        $line = '  '
        foreach ($n in 'black', 'red', 'green', 'yellow', 'blue', 'magenta', 'cyan', 'white') {
            $c = Get-Rgb $s.colors["term_$n"]; $line += "$E[48;2;$($c[0]);$($c[1]);$($c[2])m   "
        }
        Write-Host "$line$E[0m  ansi"
    }
    Write-Host ''
}

# ----------------------------------------------------------------- main
switch ($Command) {
    'restore-system' { Restore-RyokuSystem; return }
    'show' {
        if (-not (Test-Path -LiteralPath $CachePath)) { throw 'No scheme yet - run: .\ryomat.ps1 image <file>' }
        $s = Get-Content -LiteralPath $CachePath -Raw -Encoding UTF8 | ConvertFrom-Json
        $o = [ordered]@{}; foreach ($p in $s.PSObject.Properties) { $o[$p.Name] = $p.Value }
        $c = [ordered]@{}; foreach ($p in $s.colors.PSObject.Properties) { $c[$p.Name] = $p.Value }; $o.colors = $c
        Show-Scheme $o; return
    }
}

$image = $null
$seeds = @()
switch ($Command) {
    'image' {
        if (-not $Source) { throw 'usage: ryomat image <file>' }
        $image = (Resolve-Path -LiteralPath $Source).Path
        $seeds = @([Ryomat.Engine]::Extract($image, 5))
        $mono = $seeds.Count -eq 0
        if ($mono) { $seedHex = '#e2342a'; Write-Host '  image is (almost) monochrome - keeping the red sun' -ForegroundColor DarkGray }
        else {
            Write-Host ''
            Write-Host '  seeds' -ForegroundColor DarkGray
            for ($i = 0; $i -lt $seeds.Count; $i++) {
                $mark = if ($i -eq $Index) { '>' } else { ' ' }
                Write-Swatch ("$mark [$i] share {0:P0}" -f $seeds[$i].Share) $seeds[$i].Hex
            }
            $seedHex = $seeds[[Math]::Min($Index, $seeds.Count - 1)].Hex
        }
        $scheme = ConvertTo-SchemeObject ([Ryomat.Engine]::Build($seedHex, $Type, $Mode, $mono)) $image $seeds
        if ($SetWallpaper -and -not $OutDir -and -not $DryRun) { Set-DesktopWallpaper $image }
    }
    'color' {
        if ($Source -notmatch '^#?[0-9a-fA-F]{6}$') { throw "usage: ryomat color '#rrggbb'" }
        $seedHex = '#' + $Source.TrimStart('#')
        $scheme = ConvertTo-SchemeObject ([Ryomat.Engine]::Build($seedHex, $Type, $Mode, $false)) $null @()
    }
    'signature' {
        $scheme = ConvertTo-SchemeObject ([Ryomat.Engine]::Build('#e2342a', 'ryoku', $Mode, $false)) $null @()
        if ($Mode -eq 'dark') {
            # exact Ryoku defaults (ryoku/ui/Singletons/Tokens.qml)
            $sig = @{ paper = '#000000'; paper_lift = '#0a0a0a'; keycap = '#17171a'; inactive_border = '#1a1a1a'
                      ink = '#cdc4ba'; ink_dim = '#b0a9a0'; ink_muted = '#958f87'; ink_faint = '#7a756e'; sun = '#e2342a' }
            foreach ($k in $sig.Keys) { $scheme.colors[$k] = $sig[$k] }
            $scheme.colors.term_black = $sig.keycap; $scheme.colors.term_bright_black = $sig.ink_faint
            $scheme.colors.term_white = $sig.ink_dim; $scheme.colors.term_bright_white = $sig.ink
        }
        $scheme.type = 'signature'
    }
    'apply' {
        if (Test-Path -LiteralPath $CachePath) {
            $s = Get-Content -LiteralPath $CachePath -Raw -Encoding UTF8 | ConvertFrom-Json
            $scheme = [ordered]@{}; foreach ($p in $s.PSObject.Properties) { $scheme[$p.Name] = $p.Value }
            $c = [ordered]@{}; foreach ($p in $s.colors.PSObject.Properties) { $c[$p.Name] = $p.Value }; $scheme.colors = $c
            $pl = @{}
            foreach ($p in $s.palettes.PSObject.Properties) {
                $tones = @{}; foreach ($t in $p.Value.tones.PSObject.Properties) { $tones[$t.Name] = $t.Value }
                $pl[$p.Name] = @{ hue = $p.Value.hue; chroma = $p.Value.chroma; tones = $tones }
            }
            $scheme.palettes = $pl
        } else {
            & $PSCommandPath signature -Mode $Mode -OutDir $OutDir -NoSystem:$NoSystem -DryRun:$DryRun; return
        }
    }
}

Show-Scheme $scheme
if (-not $OutDir -and -not $DryRun -and $Command -ne 'apply') {
    New-Item -ItemType Directory -Force $CacheDir | Out-Null
    [IO.File]::WriteAllText($CachePath, ($scheme | ConvertTo-Json -Depth 8), $Utf8NoBom)
}
Invoke-Templates $scheme
Invoke-System $scheme
Write-Host ''
