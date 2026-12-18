# Ryoku for Windows - shared game detection (dot-sourced by ryomat.ps1 and modules\game-mode\game-mode.ps1).

# Window classes used by game engines: catches most games even if their exe is unknown.
$RyokuGameClasses = @(
    'UnrealWindow',     # Unreal Engine (also Epic launcher)
    'UnityWndClass',    # Unity
    'SDL_app',          # SDL - Dota 2, Deadlock, many indies
    'GLFW30',           # GLFW
    'LWJGL',            # Java/LWJGL games
    'Valve001',         # Source engine
    'RiotWindowClass',  # League of Legends in-game
    'CryENGINE',
    'POEWindowClass'    # Path of Exile
)

# Exes inside game folders that are never the game window.
$RyokuExeNoise = '(?i)(crash|redist|setup|unins|dxsetup|directx|dotnet|prereq|install|update|patch|report|bugsplat|' +
                 'easyanticheat|eac_|battleye|beservice|be_service|vc_?redist|helper|webhelper|subprocess|cefprocess|' +
                 'crs-|runtime|^java[w]?$|^python|^node$|^cmd$|^7z|^dxweb|^touchup|^cleanup|^ue4game$|^ue5game$|^vrmonitor)'

function Get-RyokuSteamLibraries {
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
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($l in $libs) {
        if (-not $l -or -not (Test-Path -LiteralPath $l)) { continue }
        $full = (Resolve-Path -LiteralPath $l).Path.TrimEnd('\')
        if ($seen.Add($full)) { $full }
    }
}

function Get-RyokuGameFolders {
    foreach ($lib in Get-RyokuSteamLibraries) {
        $c = Join-Path $lib 'steamapps\common'
        if (Test-Path -LiteralPath $c) {
            # Steamworks / tools folders are not games
            Get-ChildItem -LiteralPath $c -Directory |
                Where-Object { $_.Name -notmatch '(?i)^(Steamworks Shared|Steam Controller Configs|SteamVR|wallpaper_engine)$' } |
                ForEach-Object { $_.FullName }
        }
    }
    foreach ($p in @('C:\Riot Games', "$env:ProgramFiles\Epic Games", "${env:ProgramFiles(x86)}\Epic Games",
                     "$env:ProgramFiles\EA Games", "${env:ProgramFiles(x86)}\GOG Galaxy\Games", 'C:\XboxGames')) {
        if ($p -and (Test-Path -LiteralPath $p)) {
            Get-ChildItem -LiteralPath $p -Directory | ForEach-Object { $_.FullName }
        }
    }
}

# Returns @{ Processes = [string[]] (lower-case, no .exe); Classes = [string[]] }
function Get-RyokuGames([string]$Root) {
    $set = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $removed = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)

    foreach ($dir in Get-RyokuGameFolders) {
        Get-ChildItem -LiteralPath $dir -Recurse -Filter *.exe -ErrorAction SilentlyContinue |
            Where-Object { $_.BaseName -notmatch $RyokuExeNoise } |
            ForEach-Object { [void]$set.Add($_.BaseName) }
    }

    $list = Join-Path $Root 'games.txt'
    if (Test-Path -LiteralPath $list) {
        foreach ($line in Get-Content -LiteralPath $list -Encoding UTF8) {
            $t = $line.Trim()
            if (-not $t -or $t.StartsWith('#')) { continue }
            if ($t.StartsWith('!')) { [void]$removed.Add($t.Substring(1).Trim()); continue }
            [void]$set.Add(($t -replace '(?i)\.exe$', ''))
        }
    }
    foreach ($r in $removed) { [void]$set.Remove($r) }

    return @{ Processes = @($set | Sort-Object); Classes = $RyokuGameClasses }
}

# Escape for GlazeWM (Rust regex) inside a single-quoted YAML string.
function ConvertTo-RyokuRegex([string[]]$names) {
    $esc = $names | ForEach-Object { [regex]::Replace($_, '([\\.+*?()|\[\]{}^$])', '\$1') }
    return ("(?i)^(" + ($esc -join '|') + ")$") -replace "'", "''"
}
