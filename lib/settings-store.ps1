# Ryoku for Windows - settings store (dot-sourced by ryomat.ps1; RyokuSettings.exe reads and writes the same files).
#   lib\settings-defaults.json  factory values (shipped)
#   settings.json               the user's changes, only what differs from the defaults
# Everything is handled as a flat ordered dictionary: 'wm.gapInner' = 12, 'bar.clock24' = $true, ...

$script:RyokuSettingsDefaultsPath = Join-Path $PSScriptRoot 'settings-defaults.json'
$script:RyokuSettingsPath = Join-Path (Split-Path $PSScriptRoot) 'settings.json'

function ConvertTo-RyokuFlat($obj, [string]$prefix = '') {
    $flat = [ordered]@{}
    foreach ($p in $obj.PSObject.Properties) {
        if ($p.Name -like '$*') { continue }
        $k = if ($prefix) { "$prefix.$($p.Name)" } else { $p.Name }
        if ($p.Value -is [System.Management.Automation.PSCustomObject]) {
            $sub = ConvertTo-RyokuFlat $p.Value $k
            foreach ($s in $sub.Keys) { $flat[$s] = $sub[$s] }
        } else { $flat[$k] = $p.Value }
    }
    return $flat
}

function Read-RyokuJson([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    $raw = [IO.File]::ReadAllText($path, [Text.Encoding]::UTF8)
    if (-not $raw.Trim()) { return $null }
    return $raw | ConvertFrom-Json
}

function Get-RyokuSettingsDefaults {
    return ConvertTo-RyokuFlat (Read-RyokuJson $script:RyokuSettingsDefaultsPath)
}

# defaults overlaid with settings.json; unknown keys in settings.json are ignored, types follow the defaults
function Get-RyokuSettings {
    $flat = Get-RyokuSettingsDefaults
    $user = Read-RyokuJson $script:RyokuSettingsPath
    if ($user) {
        $u = ConvertTo-RyokuFlat $user
        foreach ($k in @($flat.Keys)) {
            if (-not $u.Contains($k)) { continue }
            $d = $flat[$k]; $v = $u[$k]
            try {
                if ($d -is [bool]) { $flat[$k] = [bool]$v }
                elseif ($d -is [int] -or $d -is [long] -or $d -is [double]) { $flat[$k] = [double]$v; if ([double]$v -eq [math]::Round([double]$v)) { $flat[$k] = [int]$v } }
                else { $flat[$k] = "$v" }
            } catch { }
        }
    }
    return $flat
}

# writes only the values that differ from the defaults, nested again
function Save-RyokuSettings($flat) {
    $defaults = Get-RyokuSettingsDefaults
    $root = [ordered]@{}
    foreach ($k in $flat.Keys) {
        if (-not $defaults.Contains($k)) { continue }
        if ("$($defaults[$k])" -eq "$($flat[$k])") { continue }
        $parts = $k -split '\.'
        $node = $root
        for ($i = 0; $i -lt $parts.Count - 1; $i++) {
            if (-not $node.Contains($parts[$i])) { $node[$parts[$i]] = [ordered]@{} }
            $node = $node[$parts[$i]]
        }
        $node[$parts[-1]] = $flat[$k]
    }
    $json = if ($root.Count) { $root | ConvertTo-Json -Depth 6 } else { '{}' }
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $tmp = "$script:RyokuSettingsPath.tmp"
    [IO.File]::WriteAllText($tmp, $json, $utf8)
    try { Move-Item -LiteralPath $tmp -Destination $script:RyokuSettingsPath -Force }
    catch { [IO.File]::WriteAllText($script:RyokuSettingsPath, $json, $utf8); Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue }
}

# template tokens: {{settings.<key>}} plus a few values derived for the templates
function Get-RyokuSettingsTokens {
    $s = Get-RyokuSettings
    $t = @{}
    foreach ($k in $s.Keys) {
        $v = $s[$k]
        $t["settings.$k"] = if ($v -is [bool]) { "$v".ToLower() } else { "$v" }
    }
    $right = @()
    if ($s['bar.media']) { $right += 'media' }
    if ($s['bar.cpu']) { $right += 'cpu' }
    if ($s['bar.memory']) { $right += 'memory' }
    if ($s['bar.weather']) { $right += 'open_meteo' }
    $hiddify = (Test-Path -LiteralPath (Join-Path $env:ProgramFiles 'Hiddify\Hiddify.exe')) -or (Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA 'Programs\Hiddify\Hiddify.exe'))
    # zapret: only once its service exists (install.ps1 / Ryoku Settings -> zapret creates it)
    if ($s['bar.zapret'] -and (Test-Path -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\zapret')) { $right += 'zapret' }
    if ($s['bar.vpn'] -and $hiddify) { $right += 'vpn' }   # modules\vpn: a companion of Hiddify, so only with Hiddify
    $right += 'volume', 'notifications', 'power_menu'
    $t['settings.bar.right'] = '[' + (($right | ForEach-Object { '"' + $_ + '"' }) -join ', ') + ']'
    $time = if ($s['bar.clock24']) { if ($s['bar.seconds']) { '%H:%M:%S' } else { '%H:%M' } } else { if ($s['bar.seconds']) { '%I:%M:%S %p' } else { '%I:%M %p' } }
    $t['settings.bar.clockLabel'] = "{$time}"
    $dot = [char]0xB7   # middle dot; kept out of the source so Windows PowerShell reads this file as plain ASCII
    $t['settings.bar.clockAlt'] = "{%A $dot %d %B %Y $dot $time}"
    $t['settings.bar.timeFormat'] = if ($s['bar.clock24']) { '24h' } else { '12h' }
    $t['settings.bar.opacityFrac'] = ([double]$s['bar.opacity'] / 100).ToString('0.00', [Globalization.CultureInfo]::InvariantCulture)

    # bar on which screens: '*' or "\\.\DISPLAY1,\\.\DISPLAY5" (YAML single quotes: backslashes stay as they are)
    $scr = @("$($s['bar.screens'])" -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if (-not $scr.Count -or $scr -contains '*') { $t['settings.bar.screensYaml'] = '["*"]' }
    else { $t['settings.bar.screensYaml'] = '[' + (($scr | ForEach-Object { "'" + ($_ -replace "'", "''") + "'" }) -join ', ') + ']' }

    # workspace -> monitor index (GlazeWM order, left to right); -1 = GlazeWM decides
    for ($i = 1; $i -le 9; $i++) {
        $m = [int]$s["workspaces.$i"]
        $t["settings.wsBind.$i"] = if ($m -ge 0) { ", bind_to_monitor: $m" } else { '' }
    }

    # window rules: one process name per line (".exe" optional, "#" comments)
    $toRegex = {
        param([string]$text)
        $names = @($text -split "`r?`n" | ForEach-Object { ($_ -replace '#.*$', '').Trim() -replace '\.exe$', '' } | Where-Object { $_ } | Select-Object -Unique)
        if (-not $names.Count) { return $null }
        return '(?i)^(' + (($names | ForEach-Object { [regex]::Escape($_) -replace "'", "''" }) -join '|') + ')$'
    }
    $rules = @()
    $ig = & $toRegex $s['rules.ignore']
    if ($ig) { $rules += "  - commands: ['ignore']`n    match:`n      - window_process: { regex: '$ig' }" }
    $fl = & $toRegex $s['rules.float']
    if ($fl) { $rules += "  - commands: ['set-floating --centered']`n    match:`n      - window_process: { regex: '$fl' }" }
    $t['settings.rules.yaml'] = $rules -join "`n"
    return $t
}
