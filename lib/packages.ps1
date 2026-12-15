# Ryoku for Windows - every program the rice installs (dot-sourced by install.ps1; RyokuSettings.exe keeps its own copy in src\RyokuSettings\Core\Machine.cs).
# Key: short name for install.ps1 -Skip / -Only. Probe: a command or a path that proves it is installed.
# Group: core (rice needs it), extra, nvim, apps. User: install without admin rights. Installer: winget installer type.

function Get-RyokuPackages([string]$Riot = 'LeagueOfLegends.RU') {
    $RiotId = "RiotGames.$Riot"
    $RiotFallback = $null
    if ($Riot -match '^LeagueOfLegends\.(\w+)$') {
        $RiotFallback = @{ Url = "https://lol.secure.dyn.riotcdn.net/channels/public/x/installer/current/live.$($Matches[1].ToLower()).exe"; Args = '--skip-to-install' }
    }
    $Packages = @(
        @{ Key = 'glazewm';   Id = 'glzr-io.glazewm';           Name = 'GlazeWM';          Probe = 'C:\Program Files\glzr.io\GlazeWM\glazewm.exe'; Group = 'core' },
        @{ Key = 'yasb';      Id = 'AmN.yasb';                  Name = 'YASB';             Probe = 'C:\Program Files\YASB\yasb.exe'; Group = 'core' },
        @{ Key = 'starship';  Id = 'Starship.Starship';         Name = 'starship';         Probe = 'starship';  Group = 'core' },
        @{ Key = 'fastfetch'; Id = 'Fastfetch-cli.Fastfetch';   Name = 'fastfetch';        Probe = 'fastfetch'; Group = 'core' },
        @{ Key = 'terminal';  Id = 'Microsoft.WindowsTerminal'; Name = 'Windows Terminal'; Probe = 'wt';        Group = 'core' },
        # MSI, not the default MSIX: the MSIX "pwsh" is an app alias that nvim's executable() does not see,
        # so NvLight falls back to Windows PowerShell 5.1, where its shell commands break
        @{ Key = 'pwsh';      Id = 'Microsoft.PowerShell';      Name = 'PowerShell 7';     Probe = 'C:\Program Files\PowerShell\7\pwsh.exe'; Group = 'core'; Installer = 'wix' },
        @{ Key = 'git';       Id = 'Git.Git';                   Name = 'Git';              Probe = 'git';       Group = 'core' },
        @{ Key = 'powertoys'; Id = 'Microsoft.PowerToys';       Name = 'PowerToys';        Probe = "$env:LOCALAPPDATA\PowerToys\PowerToys.exe"; Group = 'extra' },
        @{ Key = 'windhawk';  Id = 'RamenSoftware.Windhawk';    Name = 'Windhawk';         Probe = 'C:\Program Files\Windhawk\windhawk.exe'; Group = 'extra' },
        @{ Key = 'neovim';    Id = 'Neovim.Neovim';             Name = 'Neovim';           Probe = 'nvim';      Group = 'nvim' },
        @{ Key = 'ripgrep';   Id = 'BurntSushi.ripgrep.MSVC';   Name = 'ripgrep';          Probe = 'rg';        Group = 'nvim' },
        @{ Key = 'fd';        Id = 'sharkdp.fd';                Name = 'fd';               Probe = 'fd';        Group = 'nvim' },
        @{ Key = 'lazygit';   Id = 'JesseDuffield.lazygit';     Name = 'lazygit';          Probe = 'lazygit';   Group = 'nvim' },
        @{ Key = 'node';      Id = 'OpenJS.NodeJS.LTS';         Name = 'Node.js LTS';      Probe = 'node';      Group = 'nvim' },
        # a C compiler for treesitter parsers. Not LLVM: clang alone cannot link without the MSVC or MinGW libraries
        @{ Key = 'gcc';       Id = 'BrechtSanders.WinLibs.POSIX.UCRT'; Name = 'MinGW gcc (WinLibs)'; Probe = 'gcc'; Group = 'nvim' },
        @{ Key = '7zip';      Id = '7zip.7zip';                 Name = '7-Zip';            Probe = 'C:\Program Files\7-Zip\7z.exe'; Group = 'nvim' },
        @{ Key = 'vcredist';  Id = 'Microsoft.VCRedist.2015+.x64'; Name = 'VC++ runtime';  Probe = "$env:WINDIR\System32\vcruntime140_1.dll"; Group = 'apps' },
        @{ Key = 'chrome';    Id = 'Google.Chrome';             Name = 'Google Chrome';    Probe = 'C:\Program Files\Google\Chrome\Application\chrome.exe'; Group = 'apps'
           Fallback = @{ Url = 'https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi' } },
        @{ Key = 'steam';     Id = 'Valve.Steam';               Name = 'Steam';            Probe = 'C:\Program Files (x86)\Steam\steam.exe'; Group = 'apps'
           Fallback = @{ Url = 'https://cdn.akamai.steamstatic.com/client/installer/SteamSetup.exe'; Args = '/S' } },
        @{ Key = 'hiddify';   Id = 'Hiddify.Next';              Name = 'Hiddify';          Probe = 'C:\Program Files\Hiddify\Hiddify.exe'; Group = 'apps'
           Fallback = @{ Url = 'https://github.com/hiddify/hiddify-app/releases/latest/download/Hiddify-Windows-Setup-x64.exe'; Args = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' } },
        @{ Key = 'afterburner'; Id = 'Guru3D.Afterburner';      Name = 'MSI Afterburner';  Probe = 'C:\Program Files (x86)\MSI Afterburner\MSIAfterburner.exe'; Group = 'apps' },
        # User = installed without admin rights, in the user's own profile: run elevated, the Discord installer
        # would start Discord elevated right after it finishes
        @{ Key = 'discord';   Id = 'Discord.Discord';           Name = 'Discord';          Probe = "$env:LOCALAPPDATA\Discord\Update.exe"; Group = 'apps'; User = $true },
        @{ Key = 'ayugram';   Id = 'RadolynLabs.AyuGramDesktop'; Name = 'AyuGram';         Probe = 'AyuGram'; Group = 'apps'; User = $true },
        # runs qBittorrent (qbit.ps1); install.ps1 turns on WSL first, which needs one reboot
        @{ Key = 'docker';    Id = 'Docker.DockerDesktop';      Name = 'Docker Desktop';   Probe = 'C:\Program Files\Docker\Docker\Docker Desktop.exe'; Group = 'apps' },
        # last: the Riot installer also downloads the game, which takes a while
        @{ Key = 'riot';      Id = $RiotId;                     Name = "Riot Client ($Riot)"; Probe = 'C:\Riot Games\Riot Client\RiotClientServices.exe'; Group = 'apps'
           Fallback = $RiotFallback }
    )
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
