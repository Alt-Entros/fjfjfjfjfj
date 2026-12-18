# Ryoku for Windows - system integrations used by ryomat.ps1 (dot-sourced).
#   Windows accent colour  -> Start, taskbar, Settings, toggles, PowerToys Run & Command Palette, Explorer highlights
#   Command Palette        -> colorization follows the Windows accent (or the wallpaper image)
#   GlazeWM / nvim         -> live reload helpers for template post hooks

. (Join-Path $PSScriptRoot 'state.ps1')
$script:BackupPath = Join-Path (Get-RyokuStateDir) 'system-backup.json'

function ConvertTo-RyokuBytes([string]$hex) {
    $h = $hex.TrimStart('#')
    return @([Convert]::ToByte($h.Substring(0, 2), 16), [Convert]::ToByte($h.Substring(2, 2), 16), [Convert]::ToByte($h.Substring(4, 2), 16))
}
# registry DWORDs: AccentColor/AccentColorMenu are 0xAABBGGRR, ColorizationColor is 0xAARRGGBB
function ConvertTo-RyokuAbgr([string]$hex, [byte]$a = 0xFF) {
    $c = ConvertTo-RyokuBytes $hex
    return [BitConverter]::ToInt32([byte[]]@($c[0], $c[1], $c[2], $a), 0)
}
function ConvertTo-RyokuArgb([string]$hex, [byte]$a = 0xC4) {
    $c = ConvertTo-RyokuBytes $hex
    return [BitConverter]::ToInt32([byte[]]@($c[2], $c[1], $c[0], $a), 0)
}

function Send-RyokuSettingChange([string]$area) {
    if (-not ('Ryoku.Broadcast' -as [type])) {
        Add-Type -Name Broadcast -Namespace Ryoku -MemberDefinition @'
[DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
public static extern System.IntPtr SendMessageTimeout(System.IntPtr hWnd, uint Msg, System.UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out System.UIntPtr lpdwResult);
'@
    }
    $r = [UIntPtr]::Zero
    [void][Ryoku.Broadcast]::SendMessageTimeout([IntPtr]0xffff, 0x001A, [UIntPtr]::Zero, $area, 0x0002, 1000, [ref]$r)
}

function Backup-RyokuSystem {
    if (Test-Path -LiteralPath $script:BackupPath) { return }
    $acc = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Accent' -ErrorAction SilentlyContinue
    $dwm = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\DWM' -ErrorAction SilentlyContinue
    $b = [ordered]@{
        AccentPalette = if ($acc.AccentPalette) { [Convert]::ToBase64String($acc.AccentPalette) } else { $null }
        AccentColorMenu = $acc.AccentColorMenu; StartColorMenu = $acc.StartColorMenu
        AccentColor = $dwm.AccentColor; ColorizationColor = $dwm.ColorizationColor
        ColorizationAfterglow = $dwm.ColorizationAfterglow; ColorPrevalence = $dwm.ColorPrevalence
    }
    New-Item -ItemType Directory -Force (Split-Path $script:BackupPath) | Out-Null
    [IO.File]::WriteAllText($script:BackupPath, ($b | ConvertTo-Json), (New-Object System.Text.UTF8Encoding($false)))
}

function Set-RyokuAccent($colors, [bool]$titleBars) {
    Backup-RyokuSystem
    $ramp = 'accent_light3', 'accent_light2', 'accent_light1', 'accent', 'accent_dark1', 'accent_dark2', 'accent_dark3'
    $bytes = New-Object System.Collections.Generic.List[byte]
    foreach ($k in $ramp) { $c = ConvertTo-RyokuBytes $colors[$k]; $bytes.AddRange([byte[]]@($c[0], $c[1], $c[2], 0)) }
    $bytes.AddRange([byte[]]@(0, 0, 0, 0))

    $acc = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Accent'
    $dwm = 'HKCU:\Software\Microsoft\Windows\DWM'
    if (-not (Test-Path $acc)) { New-Item $acc -Force | Out-Null }
    Set-ItemProperty $acc -Name AccentPalette -Value ([byte[]]$bytes.ToArray()) -Type Binary
    Set-ItemProperty $acc -Name AccentColorMenu -Value (ConvertTo-RyokuAbgr $colors.accent) -Type DWord
    Set-ItemProperty $acc -Name StartColorMenu -Value (ConvertTo-RyokuAbgr $colors.accent_dark1) -Type DWord
    Set-ItemProperty $dwm -Name AccentColor -Value (ConvertTo-RyokuAbgr $colors.accent) -Type DWord
    Set-ItemProperty $dwm -Name ColorizationColor -Value (ConvertTo-RyokuArgb $colors.accent) -Type DWord
    Set-ItemProperty $dwm -Name ColorizationAfterglow -Value (ConvertTo-RyokuArgb $colors.accent) -Type DWord
    if ($titleBars) { Set-ItemProperty $dwm -Name ColorPrevalence -Value 1 -Type DWord }
    Send-RyokuSettingChange 'ImmersiveColorSet'
}

function Restore-RyokuSystem {
    if (-not (Test-Path -LiteralPath $script:BackupPath)) { Write-Host '  no system backup - nothing to restore'; return }
    $b = Get-Content -LiteralPath $script:BackupPath -Raw | ConvertFrom-Json
    $acc = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Accent'
    $dwm = 'HKCU:\Software\Microsoft\Windows\DWM'
    if ($b.AccentPalette) { Set-ItemProperty $acc -Name AccentPalette -Value ([Convert]::FromBase64String($b.AccentPalette)) -Type Binary }
    # values were saved as unsigned DWORDs; Set-ItemProperty wants the same bits as Int32
    $toDword = { param($v) [BitConverter]::ToInt32([BitConverter]::GetBytes([uint32][int64]$v), 0) }
    foreach ($n in 'AccentColorMenu', 'StartColorMenu') { if ($null -ne $b.$n) { Set-ItemProperty $acc -Name $n -Value (& $toDword $b.$n) -Type DWord } }
    foreach ($n in 'AccentColor', 'ColorizationColor', 'ColorizationAfterglow', 'ColorPrevalence') {
        if ($null -ne $b.$n) { Set-ItemProperty $dwm -Name $n -Value (& $toDword $b.$n) -Type DWord }
    }
    Send-RyokuSettingChange 'ImmersiveColorSet'
    Remove-Item -LiteralPath $script:BackupPath
    Write-Host '  Windows accent restored' -ForegroundColor Green
}

# Command Palette: "accent" = follow Windows accent live, "image" = wallpaper as its background, "off" = leave alone
function Set-RyokuCmdPal([string]$mode, $colors, [string]$image) {
    if ($mode -eq 'off') { return }
    $f = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.CommandPalette_8wekyb3d8bbwe\LocalState\settings.json'
    if (-not (Test-Path -LiteralPath $f)) { return }
    $raw = [IO.File]::ReadAllText($f)
    $j = $raw | ConvertFrom-Json
    $want = @{}
    if ($mode -eq 'image' -and $image) {
        $bg = $image
        if ($image -match '\.gif$') {   # CmdPal wants a still image
            Add-Type -AssemblyName System.Drawing
            $bg = Join-Path (Get-RyokuStateDir) 'cmdpal-background.png'
            $img = [System.Drawing.Image]::FromFile($image); $img.Save($bg, [System.Drawing.Imaging.ImageFormat]::Png); $img.Dispose()
            $bg = (Resolve-Path -LiteralPath $bg).Path
        }
        $want.ColorizationMode = 'Image'; $want.BackgroundImagePath = $bg
        $want.BackgroundImageOpacity = 35; $want.BackgroundImageBlurAmount = 6; $want.BackgroundImageTintIntensity = 40
    } else {
        $want.ColorizationMode = 'WindowsAccentColor'
    }
    $changed = $false
    foreach ($k in $want.Keys) {
        if ($j.PSObject.Properties[$k]) { if ("$($j.$k)" -ne "$($want[$k])") { $j.$k = $want[$k]; $changed = $true } }
        else { $j | Add-Member -NotePropertyName $k -NotePropertyValue $want[$k]; $changed = $true }
    }
    if (-not $changed) { return }
    if (-not (Test-Path -LiteralPath "$f.bak-ryoku")) { Copy-Item -LiteralPath $f "$f.bak-ryoku" }
    [IO.File]::WriteAllText($f, ($j | ConvertTo-Json -Depth 30), (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "  +  Command Palette: $($want.ColorizationMode)" -ForegroundColor Green
}

function Invoke-RyokuGlazeReload {
    if (-not (Get-Process -Name glazewm -ErrorAction SilentlyContinue)) { return }
    $cli = 'C:\Program Files\glzr.io\GlazeWM\cli\glazewm.exe'
    if (-not (Test-Path $cli)) { $cli = 'glazewm' }
    & $cli command wm-reload-config 2>$null | Out-Null
    Write-Host '     GlazeWM reloaded' -ForegroundColor DarkGray
}

# Re-apply the ryoku colorscheme in every running nvim that currently uses it (live, like Ryoku's daemon)
function Update-RyokuNvim {
    $nvim = (Get-Command nvim -ErrorAction SilentlyContinue).Source
    if (-not $nvim) { return }
    $pipes = @()
    try { $pipes = [IO.Directory]::GetFiles('\\.\pipe\') | Where-Object { $_ -match '\\nvim\.\d+\.\d+$' } } catch { }
    $n = 0
    foreach ($p in $pipes) {
        & $nvim --server $p --remote-send "<C-\><C-N>:if get(g:, 'colors_name', '') ==# 'ryoku' | colorscheme ryoku | endif<CR>" 2>$null | Out-Null
        $n++
    }
    if ($n) { Write-Host "     nvim: refreshed $n instance(s)" -ForegroundColor DarkGray }
}
