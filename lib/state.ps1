# Ryoku for Windows - where this PC's state lives (dot-sourced by every script that reads or writes it).
#
# Logs, backups of the original system values, the current palette (colors.json), the rendered Explorer theme,
# VPN and zapret state, games.detected.txt, the last Wallpaper Engine wallpaper: everything that belongs to this
# PC and this user, not to the rice. The rice folder itself holds only what is in git.
#
#   %LOCALAPPDATA%\Ryoku          default
#   $env:RYOKU_STATE              override; also how a process hands the folder to the ones it starts. Elevated
#                                 (RunAs) and SYSTEM processes get their own environment, so they are given the
#                                 folder explicitly (-State) instead.
#
# Ryoku Settings and Ryoku Agent use the same rule (src\RyokuSettings\Core\Store.cs).
# Earlier versions kept all this in <rice>\cache (plus games.detected.txt and .wallpaper-engine-state in the root):
# it is moved over the first time a script asks for the folder.

function Get-RyokuStateDir {
    $d = $env:RYOKU_STATE
    # SYSTEM without a folder handed to it would move the user's state into the system profile
    $migrate = $d -or -not [Security.Principal.WindowsIdentity]::GetCurrent().IsSystem
    if (-not $d) { $d = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Ryoku' }
    if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Force $d | Out-Null }
    $env:RYOKU_STATE = $d
    if ($migrate) { Move-RyokuLegacyState $d }
    return $d
}

function Move-RyokuLegacyState([string]$State) {
    $root = Split-Path $PSScriptRoot
    $old = Join-Path $root 'cache'
    $files = @('games.detected.txt', '.wallpaper-engine-state') | Where-Object { Test-Path -LiteralPath (Join-Path $root $_) }
    if (-not (Test-Path -LiteralPath $old) -and -not $files) { return }

    # files the new folder already has are newer than the old ones: the old copies are dropped
    foreach ($f in $files) {
        $src = Join-Path $root $f; $dst = Join-Path $State $f
        try { if (Test-Path -LiteralPath $dst) { Remove-Item -LiteralPath $src -Force } else { Move-Item -LiteralPath $src -Destination $dst } } catch { }
    }
    if (Test-Path -LiteralPath $old) {
        # /XC /XN /XO: only what the new folder does not have yet; /MOVE: delete it from cache afterwards
        & robocopy.exe $old $State /E /MOVE /XC /XN /XO /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
        if ($LASTEXITCODE -lt 8) { Remove-Item -LiteralPath $old -Recurse -Force -ErrorAction SilentlyContinue }
        $global:LASTEXITCODE = 0
    }
}

# keeps the newest $Keep "<file>.bak-<yyyyMMdd-HHmmss>" next to $Path, deletes older ones
function Remove-RyokuOldBackups([string]$Path, [int]$Keep = 3) {
    $dir = Split-Path $Path; $name = Split-Path $Path -Leaf
    if (-not (Test-Path -LiteralPath $dir)) { return }
    Get-ChildItem -LiteralPath $dir -Filter "$name.bak-*" -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '\.bak-\d{8}-\d{6}$' } | Sort-Object Name -Descending |
        Select-Object -Skip $Keep | Remove-Item -Force -ErrorAction SilentlyContinue
}
