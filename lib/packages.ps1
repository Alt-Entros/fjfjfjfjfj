# Ryoku for Windows - every program the rice installs (dot-sourced by install.ps1).
# The package list lives in lib\packages.json (shared with RyokuSettings.exe: src\RyokuSettings\Core\Machine.cs).
# Key: short name for install.ps1 -Skip / -Only. Probe: a command or a path that proves it is installed.
# Group: core (rice needs it), extra, nvim, apps. User: install without admin rights. Installer: winget installer type.

function Get-RyokuPackages([string]$Riot = 'LeagueOfLegends.RU') {
    $RiotFallback = $null
    if ($Riot -match '^LeagueOfLegends\.(\w+)$') {
        $RiotFallback = @{ Url = "https://lol.secure.dyn.riotcdn.net/channels/public/x/installer/current/live.$($Matches[1].ToLower()).exe"; Args = '--skip-to-install' }
    }
    $raw = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'packages.json'), [Text.Encoding]::UTF8) | ConvertFrom-Json
    $Packages = @(foreach ($item in $raw.packages) {
        $p = @{
            Key   = "$($item.key)"
            Id    = "$($item.id)".Replace('{riot}', $Riot)
            Name  = "$($item.name)".Replace('{riot}', $Riot)
            Probe = [Environment]::ExpandEnvironmentVariables("$($item.probe)")
            Group = "$($item.group)"
        }
        if ($item.PSObject.Properties['installer'] -and $item.installer) { $p.Installer = "$($item.installer)" }
        if ($item.PSObject.Properties['user'] -and [bool]$item.user) { $p.User = $true }
        if ($item.PSObject.Properties['fallback'] -and $item.fallback) {
            $fb = @{ Url = "$($item.fallback.url)" }
            if ($item.fallback.PSObject.Properties['args'] -and $item.fallback.args) { $fb.Args = "$($item.fallback.args)" }
            $p.Fallback = $fb
        } elseif ($p.Key -eq 'riot' -and $RiotFallback) {
            $p.Fallback = $RiotFallback
        }
        $p
    })
    return $Packages
}

# quick check, no winget: the probe command or path exists
function Test-RyokuProbe($p) {
    return [bool]((Get-Command $p.Probe -ErrorAction SilentlyContinue) -or (Test-Path -LiteralPath $p.Probe))
}

# full check: probe first, then winget's own list (catches installs in unusual places)
function Test-RyokuPackage($p) {
    if (Test-RyokuProbe $p) { return $true }
    if ($p.Installer) { return $false }   # a specific installer type is wanted; winget list would also match the other one
    # Windows PowerShell turns native stderr into errors under 'Stop' - relax it for this call
    $ErrorActionPreference = 'Continue'
    $null = winget list --id $p.Id -e --accept-source-agreements --disable-interactivity 2>$null
    return ($LASTEXITCODE -eq 0)
}
