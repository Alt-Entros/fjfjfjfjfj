<#
.SYNOPSIS
  Ryoku for Windows - full installer, works on a fresh Windows 11: apps, fonts, system settings, configs, autostart.

.DESCRIPTION
  Safe to run again: whatever is already in place is skipped or refreshed.
   1. Preflight: Windows 11, internet, unblocks this folder, execution policy, installs winget if it is missing.
   2. Apps (one UAC prompt for all of them):
        core   GlazeWM, YASB, starship, fastfetch, Windows Terminal, PowerShell 7, Git
        extra  PowerToys (Run / Command Palette follow the accent), Windhawk (Explorer theme)
        nvim   Neovim, ripgrep, fd, lazygit, Node LTS, MinGW gcc (builds treesitter parsers), 7-Zip (Mason unpacking)
        apps   Google Chrome, Steam, Hiddify, MSI Afterburner, Discord, AyuGram, Docker Desktop (+ WSL 2),
               Riot Client + League of Legends, VC++ runtime
        zapret flowseal/zapret-discord-youtube -> C:\zapret, installed as the "zapret" service
        qbit   qBittorrent in Docker: modules\qbit\docker-compose.yml -> %USERPROFILE%\Project\downlader\qbit,
               downloads to D:\downloded, started with modules\qbit\qbit.ps1 up (after the WSL reboot on a fresh system)
   3. Fonts: Space Grotesk, Fraunces, SpaceMono Nerd Font, Noto Sans JP (kanji); per user, then for all users (UAC, YASB needs it).
   4. System (HKCU, original values saved to %LOCALAPPDATA%\Ryoku\install-backup.json):
        dark mode, transparency, auto-hide taskbar, Windows Terminal as the default console.
   5. PowerShell profiles: starship prompt (+ fastfetch greeting).
   6. NvLight config for Neovim, then ryomat renders every template.
   7. Windhawk Explorer theme (if the "File Explorer Styler" mod is installed), Wallpaper Engine.
   8. Autostart: GlazeWM at logon (it starts YASB), game mode watcher.

.PARAMETER NoApps           Skip all programs (winget and zapret).
.PARAMETER NoExtras         Skip PowerToys and Windhawk.
.PARAMETER NoNvim           Skip Neovim, its tools and the NvLight config.
.PARAMETER NoDesktopApps    Skip Chrome, Steam, Hiddify, Docker, Riot, zapret and qBittorrent.
.PARAMETER Skip             Programs to leave out, by key: chrome, steam, hiddify, afterburner, discord, ayugram, docker, riot, zapret, qbit, ...
.PARAMETER Only             Install just these, by key (and 'fonts', 'nvlight', 'zapret', 'qbit'), skip every other step.
                            Used by Ryoku Settings -> Programs. Example: -Only glazewm,yasb,fonts
.PARAMETER Riot             Which Riot game to install with the Riot Client (winget id after "RiotGames."):
                            LeagueOfLegends.RU (default), LeagueOfLegends.EUW, Valorant.EU, ...
.PARAMETER ZapretDir        Where zapret goes (no spaces or Cyrillic). Default C:\zapret.
.PARAMETER ZapretStrategy   Strategy file to run as a service: general (default), "general (ALT2)", ...
                            "auto" = test every strategy and keep the best (modules\zapret\zapret.ps1 tune, 2-3 min;
                            general when none is picked). The USB first sign-in uses auto.
                            "none" = only download it, choose later in Ryoku Settings -> zapret.
.PARAMETER NoFonts          Skip font download.
.PARAMETER NoSystem         Do not touch dark mode / transparency / taskbar / default terminal.
.PARAMETER KeepTaskbar      Leave the Windows taskbar visible (no auto-hide).
.PARAMETER NoGreeting       Do not run fastfetch when a shell opens.
.PARAMETER NoAutostart      Do not start GlazeWM / helpers at logon.
.PARAMETER Wallpaper        Image to use as wallpaper and palette source.
.PARAMETER WallpaperEngine  Take the palette from Wallpaper Engine and keep following it.
.PARAMETER SystemFont       Also replace the Windows UI font with Space Grotesk (asks UAC, needs sign-out).
.PARAMETER Start            Start GlazeWM when done.
.PARAMETER RestoreSystem    Undo step 4 and the accent colour, then exit.

.EXAMPLE
  .\install.ps1 -Start
  .\install.ps1 -Skip steam,riot -ZapretStrategy "general (ALT2)"
  .\install.ps1 -Riot Valorant.EU -WallpaperEngine
  .\install.ps1 -RestoreSystem
#>
[CmdletBinding()]
param(
    [switch]$NoApps,
    [switch]$NoExtras,
    [switch]$NoNvim,
    [switch]$NoDesktopApps,
    [string[]]$Skip = @(),
    [string[]]$Only = @(),
    [string]$Riot = 'LeagueOfLegends.RU',
    [string]$ZapretDir = 'C:\zapret',
    [string]$ZapretStrategy = 'general',
    [switch]$NoFonts,
    [switch]$NoSystem,
    [switch]$KeepTaskbar,
    [switch]$NoGreeting,
    [switch]$NoAutostart,
    [string]$Wallpaper,
    [switch]$WallpaperEngine,
    [switch]$SystemFont,
    [switch]$Start,
    [switch]$RestoreSystem,
    [string]$AdminPhase   # internal: path of the job file for the elevated part
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Root = $PSScriptRoot
# this PC's state (logs, backups): %LOCALAPPDATA%\Ryoku. The elevated half may run as another account:
# it uses the folder its job file is in.
if ($AdminPhase) { $env:RYOKU_STATE = Split-Path $AdminPhase }
. (Join-Path $Root 'lib\state.ps1')
$State = Get-RyokuStateDir
$SysBackup = Join-Path $State 'install-backup.json'
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
# "-Skip a,b" arrives as one string when the script is started with -File
$Skip = @($Skip | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim().ToLower() } | Where-Object { $_ })
$Only = @($Only | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim().ToLower() } | Where-Object { $_ })
$Full = $Only.Count -eq 0   # -Only: just the listed programs, none of the other steps

. (Join-Path $Root 'lib\system.ps1')   # Send-RyokuSettingChange, Restore-RyokuSystem

$script:Failed = New-Object System.Collections.Generic.List[string]
$script:Notes = New-Object System.Collections.Generic.List[string]
$script:RestartExplorer = $false

function Write-Step([string]$t) { Write-Host ''; Write-Host "== $t" -ForegroundColor Red }
function Write-Ok([string]$t) { Write-Host "  +  $t" -ForegroundColor Green }
function Write-Skip([string]$t) { Write-Host "  =  $t" -ForegroundColor DarkGray }
function Write-Warn([string]$t) { Write-Host "  !  $t" -ForegroundColor Yellow }

# run one stage; a failure is reported at the end instead of stopping everything
function Invoke-Stage([string]$Name, [scriptblock]$Body) {
    Write-Step $Name
    try { & $Body }
    catch {
        Write-Host "  x  $($_.Exception.Message)" -ForegroundColor Red
        $script:Failed.Add("$Name - $($_.Exception.Message)")
    }
}

function Update-SessionPath {
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
    $apps = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps'   # winget / wt aliases
    if ($env:Path -notlike "*$apps*") { $env:Path += ";$apps" }
}

function Test-Admin {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-WithRetry([string]$Url, [string]$OutFile) {
    for ($i = 1; $i -le 3; $i++) {
        try { Invoke-WebRequest -Uri $Url -OutFile $OutFile -UseBasicParsing -UserAgent 'ryoku-installer'; return }
        catch { if ($i -eq 3) { throw "download failed: $Url ($($_.Exception.Message))" }; Start-Sleep -Seconds (2 * $i) }
    }
}

function Get-LatestRelease([string]$Repo) {
    Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases/latest" -UseBasicParsing -Headers @{ 'User-Agent' = 'ryoku-installer' }
}

function New-TempDir([string]$Tag) {
    $d = Join-Path $env:TEMP "ryoku-$Tag-$(Get-Random)"
    New-Item -ItemType Directory -Force $d | Out-Null
    return $d
}

# start a program as the normal (non-elevated) user, even from an elevated shell
function Start-AsUser([string]$Exe, [string]$Arguments) {
    if (-not (Test-Admin)) { Start-Process $Exe -ArgumentList $Arguments; return }
    $cmd = Join-Path $State 'start-as-user.cmd'
    [IO.File]::WriteAllText($cmd, "@start `"`" `"$Exe`" $Arguments`r`n", [Text.Encoding]::ASCII)
    Start-Process explorer.exe -ArgumentList "`"$cmd`""   # the shell runs it with the user's own token
}

# ===================================================================== packages
. (Join-Path $Root 'lib\packages.ps1')
$Packages = Get-RyokuPackages $Riot
function Test-Package($p) { return Test-RyokuPackage $p }

function Install-Fallback($p) {
    $f = $p.Fallback
    $dir = New-TempDir 'setup'
    try {
        $file = Join-Path $dir ([IO.Path]::GetFileName(([Uri]$f.Url).AbsolutePath))
        Write-Host "     direct download: $($f.Url)" -ForegroundColor DarkGray
        Get-WithRetry $f.Url $file
        if ($file -like '*.msi') { $proc = Start-Process msiexec.exe -ArgumentList "/i `"$file`" /qn /norestart" -Wait -PassThru }
        elseif ($f.Args) { $proc = Start-Process $file -ArgumentList $f.Args -Wait -PassThru }
        else { $proc = Start-Process $file -Wait -PassThru }
        return ($proc.ExitCode -in @(0, 3010))
    } finally { Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue }
}

function Install-Package($p) {
    Write-Host "  v  $($p.Name)  ($($p.Id))"
    $ErrorActionPreference = 'Continue'
    $extra = @()
    if ($p.Installer) { $extra = @('--installer-type', $p.Installer) }
    winget install --id $p.Id -e --source winget @extra --silent --accept-package-agreements --accept-source-agreements --disable-interactivity
    $code = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    # 0x8A15002B / 0x8A150061: nothing to upgrade / already installed
    if ($code -eq 0 -or $code -in @(-1978335189, -1978335135)) { Write-Ok $p.Name; return }
    if ($p.Fallback) {
        Write-Warn "winget failed ($code), trying the vendor installer"
        try { if (Install-Fallback $p) { Write-Ok "$($p.Name) (direct)"; return } } catch { Write-Warn $_.Exception.Message }
    }
    Write-Host "  x  $($p.Name): winget exit code $code" -ForegroundColor Red
    $script:Failed.Add("app $($p.Name) ($($p.Id)) - winget exit $code")
}

# ======================================================================== winget
function Install-Winget {
    Update-SessionPath
    if (Get-Command winget -ErrorAction SilentlyContinue) { Write-Skip 'winget present'; return }
    # on a fresh install App Installer is often staged but not registered for the user yet
    try { Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe -ErrorAction Stop } catch { }
    Start-Sleep -Seconds 3; Update-SessionPath
    if (Get-Command winget -ErrorAction SilentlyContinue) { Write-Ok 'winget registered'; return }

    Write-Host '  v  winget (App Installer) from github.com/microsoft/winget-cli, ~300 MB' -ForegroundColor DarkGray
    $rel = Get-LatestRelease 'microsoft/winget-cli'
    $bundle = $rel.assets | Where-Object { $_.name -like '*.msixbundle' } | Select-Object -First 1
    $deps = $rel.assets | Where-Object { $_.name -eq 'DesktopAppInstaller_Dependencies.zip' } | Select-Object -First 1
    if (-not $bundle -or -not $deps) { throw 'winget release assets not found' }
    $dir = New-TempDir 'winget'
    try {
        $bf = Join-Path $dir $bundle.name; $df = Join-Path $dir $deps.name
        Get-WithRetry $bundle.browser_download_url $bf
        Get-WithRetry $deps.browser_download_url $df
        Expand-Archive -LiteralPath $df -DestinationPath (Join-Path $dir 'deps') -Force
        $arch = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'x64' }
        $appx = @(Get-ChildItem (Join-Path $dir "deps\$arch") -Filter *.appx | ForEach-Object { $_.FullName })
        Add-AppxPackage -Path $bf -DependencyPath $appx -ForceApplicationShutdown
    } finally { Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Seconds 3; Update-SessionPath
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { throw 'winget still not available - install "App Installer" from the Microsoft Store' }
    $ErrorActionPreference = 'Continue'
    winget source update --disable-interactivity 2>$null | Out-Null
    Write-Ok 'winget installed'
}

# ======================================================================== zapret
. (Join-Path $Root 'modules\zapret\zapret-lib.ps1')   # Install-ZapretService, Test-ZapretFiles, ...

# readable without admin, so a re-run does not ask for UAC just to find that nothing changed
function Test-ZapretDone([string]$dir, [string]$strategy) {
    if (-not (Test-Path -LiteralPath (Join-Path $dir 'bin\winws.exe'))) { return $false }
    if ($strategy -eq 'none') { return $true }
    $svc = Get-Service zapret -ErrorAction SilentlyContinue
    return ($svc -and $svc.Status -eq 'Running' -and ($strategy -eq 'auto' -or (Get-ZapretCurrent) -eq $strategy))
}

function Install-Zapret([string]$dir, [string]$strategy) {
    if ($dir -match '\s' -or $dir -match '[^\x00-\x7F]') { throw "zapret path must have no spaces or Cyrillic: $dir" }
    if (Test-Path -LiteralPath (Join-Path $dir 'bin\winws.exe')) {
        Write-Skip "zapret already in $dir (update: .\modules\zapret\zapret.ps1 update, or Ryoku Settings -> zapret)"
    } else {
        $rel = Get-LatestRelease 'Flowseal/zapret-discord-youtube'
        $zip = $rel.assets | Where-Object { $_.name -like '*.zip' } | Select-Object -First 1
        if (-not $zip) { throw 'zapret release zip not found' }
        Write-Host "  v  zapret $($rel.tag_name)"
        $tmp = New-TempDir 'zapret'
        try {
            $zf = Join-Path $tmp $zip.name
            Get-WithRetry $zip.browser_download_url $zf
            Expand-Archive -LiteralPath $zf -DestinationPath (Join-Path $tmp 'x') -Force
            $src = Get-ChildItem (Join-Path $tmp 'x') -Recurse -Filter 'service.bat' | Select-Object -First 1
            if (-not $src) { throw 'service.bat not found in the zapret archive' }
            New-Item -ItemType Directory -Force $dir | Out-Null
            Copy-Item -Path (Join-Path $src.DirectoryName '*') -Destination $dir -Recurse -Force
        } finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
        Write-Ok "zapret -> $dir"
    }
    Test-ZapretFiles $dir
    if ($strategy -eq 'none') { $script:Notes.Add("zapret: pick a strategy in Ryoku Settings -> zapret (or $dir\service.bat -> Install Service)"); return }
    if ($strategy -eq 'auto') {   # test every strategy and keep the one that opens YouTube and Discord
        & (Join-Path $Root 'modules\zapret\zapret.ps1') tune -Dir $dir
        $tuned = -not $LASTEXITCODE
        if ((Get-Service zapret -ErrorAction SilentlyContinue) -and (Get-ZapretCurrent)) { return }
        # nothing picked (all opens without zapret, no strategy helped, or the test failed): a fresh system still gets the service
        Write-Warn "zapret: auto-detection $(if ($tuned) { 'kept no strategy' } else { 'failed' }) - using 'general' (see $State\zapret\zapret.log)"
        $strategy = 'general'
    }
    Install-ZapretService $dir $strategy
}

# ===================================================================== WSL
# Docker Desktop runs its engine in WSL 2. Turning WSL on takes effect after a reboot.
function Install-Wsl {
    $ErrorActionPreference = 'Continue'
    $null = wsl.exe --status 2>$null
    if ($LASTEXITCODE -eq 0) { Write-Skip 'WSL already on'; return }
    Write-Host '  v  WSL 2 (for Docker Desktop)'
    wsl.exe --install --no-distribution
    $code = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    if ($code -eq 0 -or $code -eq 3010) {
        Write-Ok 'WSL 2'
        $script:Notes.Add('WSL was turned on for Docker Desktop: reboot once, then start qBittorrent with .\modules\qbit\qbit.ps1 up')
    } else {
        $script:Failed.Add("WSL - wsl --install exit $code (turn on virtualization in BIOS, then .\install.ps1 -Only docker)")
    }
}

# ================================================================== admin phase
# everything that needs admin rights runs here, in one elevated process (one UAC prompt)
function Invoke-AdminPhase($job) {
    # the first-sign-in launcher from the USB (usb.ps1) has done its job once the install is running
    $firstRun = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\StartUp\Ryoku setup.cmd'
    if (Test-Path -LiteralPath $firstRun) { Remove-Item -LiteralPath $firstRun -Force -ErrorAction SilentlyContinue }

    if ($job.Packages.Count) {
        Write-Step 'Apps (winget)'
        $ids = @($job.Packages)
        if ($ids -contains 'docker') { Install-Wsl }
        foreach ($p in ($Packages | Where-Object { $ids -contains $_.Key })) {
            try { Install-Package $p } catch { $script:Failed.Add("app $($p.Name) - $($_.Exception.Message)") }
        }
    }
    if ($job.Zapret) {
        Invoke-Stage 'zapret' { Install-Zapret $job.Zapret.Dir $job.Zapret.Strategy }
    }
}

if ($AdminPhase) {
    try { Start-Transcript -Path (Join-Path $State 'install-admin.log') -Force | Out-Null } catch { }
    $job = Get-Content -LiteralPath $AdminPhase -Raw | ConvertFrom-Json
    Update-SessionPath
    try { Invoke-AdminPhase $job } catch { $script:Failed.Add("admin - $($_.Exception.Message)") }
    $res = @{ Failed = @($script:Failed); Notes = @($script:Notes) }
    [IO.File]::WriteAllText("$AdminPhase.result", ($res | ConvertTo-Json), $Utf8NoBom)
    try { Stop-Transcript | Out-Null } catch { }
    exit 0
}

# ------------------------------------------------------------ system settings (step 4)
$SysValues = @(
    @{ Key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'; Name = 'AppsUseLightTheme';   Value = 0; Type = 'DWord' },
    @{ Key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'; Name = 'SystemUsesLightTheme'; Value = 0; Type = 'DWord' },
    @{ Key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'; Name = 'EnableTransparency';   Value = 1; Type = 'DWord' },
    # Windows Terminal hosts every console app (cmd, powershell, ...)
    @{ Key = 'HKCU:\Console\%%Startup'; Name = 'DelegationConsole';  Value = '{2EACA947-7F5F-4CFA-BA87-8F7FBEEFBE69}'; Type = 'String' },
    @{ Key = 'HKCU:\Console\%%Startup'; Name = 'DelegationTerminal'; Value = '{E12CFF52-A866-4C77-9A90-F570A7AA2C6B}'; Type = 'String' }
)
$TaskbarKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StuckRects3'

function Save-SystemBackup {
    if (Test-Path -LiteralPath $SysBackup) { return }   # keep the very first (original) state
    $saved = @(foreach ($v in $SysValues) {
        $cur = (Get-ItemProperty -LiteralPath $v.Key -Name $v.Name -ErrorAction SilentlyContinue).($v.Name)
        [ordered]@{ Key = $v.Key; Name = $v.Name; Type = $v.Type; Value = $cur }
    })
    $b = [ordered]@{ settings = $saved; taskbar = $null }
    $tb = (Get-ItemProperty -LiteralPath $TaskbarKey -Name Settings -ErrorAction SilentlyContinue).Settings
    if ($tb) { $b.taskbar = [Convert]::ToBase64String($tb) }
    [IO.File]::WriteAllText($SysBackup, ($b | ConvertTo-Json -Depth 5), $Utf8NoBom)
}

function Set-TaskbarAutoHide([bool]$on) {
    $s = (Get-ItemProperty -LiteralPath $TaskbarKey -Name Settings -ErrorAction SilentlyContinue).Settings
    if (-not $s -or $s.Length -lt 9) { Write-Warn 'taskbar settings not found - set auto-hide in Settings'; return }
    $want = if ($on) { [byte]($s[8] -bor 0x01) } else { [byte]($s[8] -band 0xFE) }
    if ($s[8] -eq $want) { Write-Skip "taskbar auto-hide already $(if ($on) { 'on' } else { 'off' })"; return }
    $s[8] = $want
    Set-ItemProperty -LiteralPath $TaskbarKey -Name Settings -Value ([byte[]]$s) -Type Binary
    $script:RestartExplorer = $true
    Write-Ok "taskbar auto-hide $(if ($on) { 'on' } else { 'off' })"
}

function Restore-SystemSettings {
    if (-not (Test-Path -LiteralPath $SysBackup)) { Write-Skip 'no install backup - system settings untouched'; return }
    $b = Get-Content -LiteralPath $SysBackup -Raw | ConvertFrom-Json
    foreach ($v in $b.settings) {
        if ($null -eq $v.Value) { Remove-ItemProperty -LiteralPath $v.Key -Name $v.Name -ErrorAction SilentlyContinue }
        else {
            if (-not (Test-Path -LiteralPath $v.Key)) { New-Item -Path $v.Key -Force | Out-Null }
            Set-ItemProperty -LiteralPath $v.Key -Name $v.Name -Value $v.Value -Type $v.Type
        }
    }
    if ($b.taskbar) {
        Set-ItemProperty -LiteralPath $TaskbarKey -Name Settings -Value ([Convert]::FromBase64String($b.taskbar)) -Type Binary
        $script:RestartExplorer = $true
    }
    Remove-Item -LiteralPath $SysBackup
    Send-RyokuSettingChange 'ImmersiveColorSet'
    Write-Ok 'dark mode / transparency / taskbar / default terminal restored'
}

function Restart-Explorer {
    if (-not $script:RestartExplorer) { return }
    Write-Host '     restarting Explorer to apply the taskbar change...' -ForegroundColor DarkGray
    Get-Process explorer -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Seconds 3   # Windows restarts the shell by itself
    if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }
}

if ($RestoreSystem) {
    Write-Step 'Restore system'
    Restore-SystemSettings
    Restore-RyokuSystem
    Restart-Explorer
    Write-Host ''
    Write-Host 'Done. Fonts, apps and configs are left in place (system font: .\system-font.ps1 -Revert).'
    return
}

$log = Join-Path $State 'install.log'
try { Start-Transcript -Path $log -Force | Out-Null } catch { }

Write-Host ''
Write-Host '  Ryoku for Windows - installer' -ForegroundColor Red
Write-Host "  log: $log" -ForegroundColor DarkGray

# ----------------------------------------------------------------- 1. preflight
Invoke-Stage 'Preflight' {
    $build = [Environment]::OSVersion.Version.Build
    if ($build -lt 22000) { Write-Warn "Windows build $build - Ryoku targets Windows 11, some parts may not work" }
    else { Write-Skip "Windows 11 build $build" }

    if (Test-Admin) { Write-Warn 'running elevated - fine, but a normal window is enough (it asks for admin once, for the apps)' }

    # a folder copied from a downloaded zip is marked "from the internet"; RemoteSigned would block its scripts
    Get-ChildItem -LiteralPath $Root -Recurse -File -Include *.ps1, *.vbs, *.cs, *.cmd, *.exe | Unblock-File
    if ((Get-ExecutionPolicy -Scope CurrentUser) -in @('Undefined', 'Restricted')) {
        # Started with -ExecutionPolicy Bypass (install.cmd), PowerShell saves the value and then still throws
        # "overridden by a policy defined at a more specific scope" - that is not a failure.
        try { Set-ExecutionPolicy -Scope CurrentUser RemoteSigned -Force -ErrorAction Stop } catch [System.Security.SecurityException] { }
        if ((Get-ExecutionPolicy -Scope CurrentUser) -ne 'RemoteSigned') { throw 'could not set the execution policy (CurrentUser) to RemoteSigned' }
        Write-Ok 'execution policy (CurrentUser) -> RemoteSigned, so profile scripts can run'
    } else { Write-Skip "execution policy: $(Get-ExecutionPolicy -Scope CurrentUser)" }

    try { $null = Invoke-WebRequest -Uri 'https://github.com' -Method Head -UseBasicParsing -TimeoutSec 15; Write-Skip 'internet ok' }
    catch { Write-Warn 'github.com is not reachable - downloads will fail' }

    # leftovers of uninstalled software (e.g. PostgreSQL) pointing at a missing CA file break pip and Mason
    foreach ($n in 'CURL_CA_BUNDLE', 'REQUESTS_CA_BUNDLE', 'SSL_CERT_FILE') {
        foreach ($scope in 'User', 'Machine') {
            $v = [Environment]::GetEnvironmentVariable($n, $scope)
            if ($v -and -not (Test-Path -LiteralPath $v)) {
                Write-Warn "$n ($scope) points to a missing file: $v"
                $script:Notes.Add("Remove the $scope variable $n (file $v is gone): pip and Mason Python packages fail because of it")
                Remove-Item "Env:$n" -ErrorAction SilentlyContinue   # at least not for this run
            }
        }
    }
}

# ---------------------------------------------------------------------- 2. apps
if (-not $NoApps) {
    Invoke-Stage 'winget' { Install-Winget }

    Invoke-Stage 'Apps' {
        $want = @($Packages | Where-Object {
            if (-not $Full) { return ($Only -contains $_.Key) }
            ($_.Group -eq 'core') -or
            ($_.Group -eq 'extra' -and -not $NoExtras) -or
            ($_.Group -eq 'nvim' -and -not $NoNvim) -or
            ($_.Group -eq 'apps' -and -not $NoDesktopApps)
        } | Where-Object { $Skip -notcontains $_.Key -and -not ($_.Key -eq 'riot' -and $Riot -eq 'none') })
        $missing = New-Object System.Collections.Generic.List[string]
        $haveWinget = [bool](Get-Command winget -ErrorAction SilentlyContinue)
        foreach ($p in $want) {
            if (Test-Package $p) { Write-Skip "$($p.Name) already installed" }
            elseif (-not $haveWinget -and -not $p.Fallback) { $script:Failed.Add("app $($p.Name) - no winget") }
            else { $missing.Add($p.Key); Write-Host "  .  $($p.Name) - will be installed" }
        }
        $zapret = $null
        if (($Full -and -not $NoDesktopApps -and $Skip -notcontains 'zapret') -or $Only -contains 'zapret') {
            if (Test-ZapretDone $ZapretDir $ZapretStrategy) { Write-Skip "zapret already set up in $ZapretDir ($ZapretStrategy)" }
            else { $zapret = @{ Dir = $ZapretDir; Strategy = $ZapretStrategy }; Write-Host "  .  zapret ($ZapretStrategy) - will be set up" }
        }

        # per-user apps first, right here without elevation
        foreach ($p in ($Packages | Where-Object { $_.User -and $missing -contains $_.Key })) {
            try { Install-Package $p } catch { $script:Failed.Add("app $($p.Name) - $($_.Exception.Message)") }
        }
        if ($missing -contains 'ayugram') {
            # winget installs AyuGram as a portable zip: no Start menu entry of its own
            $exe = Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages') -Filter 'RadolynLabs.AyuGramDesktop_*' -Directory -ErrorAction SilentlyContinue |
                ForEach-Object { Join-Path $_.FullName 'AyuGram.exe' } | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
            if ($exe) {
                $lnk = Join-Path ([Environment]::GetFolderPath('Programs')) 'AyuGram.lnk'
                $sc = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
                $sc.TargetPath = $exe; $sc.WorkingDirectory = Split-Path $exe; $sc.Save()
                Write-Ok 'AyuGram: Start menu shortcut'
            }
        }
        $adminMissing = @($missing | Where-Object { $k = $_; -not ($Packages | Where-Object { $_.Key -eq $k -and $_.User }) })

        $job = @{ Packages = @($adminMissing); Zapret = $zapret }
        if (-not $adminMissing.Count -and -not $zapret) { }
        elseif (Test-Admin) {
            Invoke-AdminPhase ($job | ConvertTo-Json -Depth 4 | ConvertFrom-Json)
        } else {
            $jobFile = Join-Path $State 'install-admin.json'
            [IO.File]::WriteAllText($jobFile, ($job | ConvertTo-Json -Depth 4), $Utf8NoBom)
            Remove-Item "$jobFile.result" -ErrorAction SilentlyContinue
            Write-Host '     installing as administrator in a separate window (UAC prompt)...' -ForegroundColor DarkGray
            $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-AdminPhase', "`"$jobFile`"",
                         '-Riot', $Riot)
            try { $null = Start-Process powershell.exe -Verb RunAs -Wait -PassThru -ArgumentList $argList }
            catch { throw 'admin rights were not granted - apps and zapret were skipped' }
            if (-not (Test-Path -LiteralPath "$jobFile.result")) { throw "the admin window closed early - see $State\install-admin.log" }
            $res = Get-Content -LiteralPath "$jobFile.result" -Raw | ConvertFrom-Json
            foreach ($f in @($res.Failed)) { if ($f) { $script:Failed.Add($f); Write-Host "  x  $f" -ForegroundColor Red } }
            foreach ($n in @($res.Notes)) { if ($n) { $script:Notes.Add($n) } }
            if (-not $res.Failed) { Write-Ok 'done' }
        }
        Update-SessionPath

        # 7-Zip does not put itself on PATH; Mason needs "7z" to unpack .gz packages on Windows
        $sevenZip = 'C:\Program Files\7-Zip'
        if ((Test-Path "$sevenZip\7z.exe") -and -not (Get-Command 7z -ErrorAction SilentlyContinue)) {
            $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
            [Environment]::SetEnvironmentVariable('Path', ($userPath.TrimEnd(';') + ";$sevenZip"), 'User')
            Update-SessionPath
            Write-Ok '7-Zip added to user PATH'
        }
        # tree-sitter builds parsers with cl.exe (MSVC) unless CC says otherwise
        if (-not $NoNvim -and (Get-Command gcc -ErrorAction SilentlyContinue) -and -not (Get-Command cl -ErrorAction SilentlyContinue) -and
            -not [Environment]::GetEnvironmentVariable('CC', 'User')) {
            [Environment]::SetEnvironmentVariable('CC', 'gcc', 'User')
            $env:CC = 'gcc'
            Write-Ok 'CC=gcc (treesitter compiles parsers with MinGW)'
        }
        if ($missing -contains 'hiddify') { $script:Notes.Add('Hiddify: add your subscription link (Hiddify -> + -> paste from clipboard)') }
        if ($zapret -and $ZapretStrategy -ne 'none') {
            $script:Notes.Add("zapret: if YouTube/Discord still do not open, try another strategy: .\install.ps1 -ZapretStrategy `"general (ALT2)`" (or $ZapretDir\service.bat)")
            if ($want.Key -contains 'riot') { $script:Notes.Add("Vanguard may refuse to start while zapret runs (WinDivert). Then stop it: sc stop zapret") }
        }
    }

    # qBittorrent in Docker: compose file into the project folder, downloads to D:\downloded
    if (($Full -and -not $NoDesktopApps -and $Skip -notcontains 'qbit' -and $Skip -notcontains 'docker') -or
        $Only -contains 'qbit' -or $Only -contains 'docker') {
        Invoke-Stage 'qBittorrent (Docker)' {
            $qbit = Join-Path $Root 'modules\qbit\qbit.ps1'
            & $qbit install
            $dockerCli = (Get-Command docker -ErrorAction SilentlyContinue) -or (Test-Path 'C:\Program Files\Docker\Docker\resources\bin\docker.exe')
            $ErrorActionPreference = 'Continue'
            $wslOn = $false; $null = wsl.exe --status 2>$null; if ($LASTEXITCODE -eq 0) { $wslOn = $true }
            $ErrorActionPreference = 'Stop'
            if ($dockerCli -and $wslOn) { & $qbit up }
            elseif ($dockerCli) { Write-Warn 'Docker Desktop is installed, WSL needs a reboot - then: .\modules\qbit\qbit.ps1 up' }
            else { Write-Warn 'Docker Desktop is not installed - qBittorrent starts once it is (.\install.ps1 -Only docker, reboot, .\modules\qbit\qbit.ps1 up)' }
        }
    }
}

# --------------------------------------------------------------------- 3. fonts
if ((-not $NoFonts -and $Full) -or $Only -contains 'fonts') {
    Invoke-Stage 'Fonts' {
        $fontDir = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts'
        $regKey = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts'
        New-Item -ItemType Directory -Force $fontDir | Out-Null
        if (-not (Test-Path $regKey)) { New-Item $regKey -Force | Out-Null }

        $sources = @(
            @{ Name = 'Space Grotesk';       Probe = 'SpaceGrotesk*';       File = 'SpaceGrotesk-Variable.ttf'; Url = 'https://github.com/google/fonts/raw/main/ofl/spacegrotesk/SpaceGrotesk%5Bwght%5D.ttf' },
            @{ Name = 'Fraunces';            Probe = 'Fraunces*';           File = 'Fraunces-Variable.ttf';     Url = 'https://github.com/google/fonts/raw/main/ofl/fraunces/Fraunces%5BSOFT,WONK,opsz,wght%5D.ttf' },
            @{ Name = 'Noto Sans JP';        Probe = 'NotoSansJP*';         File = 'NotoSansJP-Variable.ttf';   Url = 'https://github.com/google/fonts/raw/main/ofl/notosansjp/NotoSansJP%5Bwght%5D.ttf' },
            @{ Name = 'SpaceMono Nerd Font'; Probe = 'SpaceMonoNerdFont*';  File = 'SpaceMono.zip';             Url = 'https://github.com/ryanoasis/nerd-fonts/releases/latest/download/SpaceMono.zip' }
        )
        $dl = New-TempDir 'fonts'
        try {
            foreach ($s in $sources) {
                if (Get-ChildItem -LiteralPath $fontDir -Filter $s.Probe -ErrorAction SilentlyContinue) { Write-Skip "$($s.Name) already installed"; continue }
                Write-Host "  v  $($s.Name)"
                $out = Join-Path $dl $s.File
                Get-WithRetry $s.Url $out
                if ($out -like '*.zip') { Expand-Archive -LiteralPath $out -DestinationPath (Join-Path $dl 'nf') -Force }
            }
            $files = @(Get-ChildItem $dl -Recurse -Include *.ttf, *.otf)
            if ($files.Count) {
                Add-Type -AssemblyName System.Drawing
                if (-not ('Ryoku.FontApi' -as [type])) {
                    Add-Type -Name FontApi -Namespace Ryoku -MemberDefinition @'
[DllImport("gdi32.dll", CharSet = CharSet.Unicode)] public static extern int AddFontResource(string file);
[DllImport("user32.dll")] public static extern bool PostMessage(System.IntPtr hWnd, uint msg, System.IntPtr w, System.IntPtr l);
'@
                }
                foreach ($f in $files) {
                    $dest = Join-Path $fontDir $f.Name
                    Copy-Item -LiteralPath $f.FullName -Destination $dest -Force
                    $pfc = New-Object System.Drawing.Text.PrivateFontCollection
                    try { $pfc.AddFontFile($dest); $family = $pfc.Families[0].Name } catch { $family = $f.BaseName } finally { $pfc.Dispose() }
                    Set-ItemProperty -Path $regKey -Name "$family $($f.BaseName) (TrueType)" -Value $dest
                    [void][Ryoku.FontApi]::AddFontResource($dest)   # usable right away, without signing out
                }
                [void][Ryoku.FontApi]::PostMessage([IntPtr]0xffff, 0x001D, [IntPtr]::Zero, [IntPtr]::Zero)   # WM_FONTCHANGE
                Write-Ok "$($files.Count) font files installed to $fontDir"
            }
        } finally { Remove-Item $dl -Recurse -Force -ErrorAction SilentlyContinue }
        # and for all users: YASB (Qt) does not see per-user fonts - its Nerd Font icons would be boxes (one UAC prompt)
        & (Join-Path $Root 'lib\fonts-machine.ps1')
    }
}

# -------------------------------------------------------------------- 4. system
if (-not $NoSystem -and $Full) {
    Invoke-Stage 'System settings' {
        Save-SystemBackup
        foreach ($v in $SysValues) {
            if ($v.Name -like 'Delegation*' -and -not (Get-Command wt -ErrorAction SilentlyContinue)) { continue }
            if (-not (Test-Path -LiteralPath $v.Key)) { New-Item -Path $v.Key -Force | Out-Null }
            $cur = (Get-ItemProperty -LiteralPath $v.Key -Name $v.Name -ErrorAction SilentlyContinue).($v.Name)
            if ("$cur" -eq "$($v.Value)") { Write-Skip "$($v.Name) = $($v.Value)"; continue }
            Set-ItemProperty -LiteralPath $v.Key -Name $v.Name -Value $v.Value -Type $v.Type
            Write-Ok "$($v.Name) = $($v.Value)"
        }
        Send-RyokuSettingChange 'ImmersiveColorSet'
        if (-not $KeepTaskbar) { Set-TaskbarAutoHide $true }
        Write-Host "     originals saved to $SysBackup  (undo: .\install.ps1 -RestoreSystem)" -ForegroundColor DarkGray
    }
}

# ---------------------------------------------------------- 5. shell profile
if ($Full) {
Invoke-Stage 'PowerShell profiles' {
    . (Join-Path $Root 'lib\profile.ps1')
    . (Join-Path $Root 'lib\settings-store.ps1')
    # the greeting follows Ryoku Settings (shell.greeting) unless -NoGreeting says no
    $greet = (-not $NoGreeting) -and [bool](Get-RyokuSettings)['shell.greeting']
    foreach ($pf in Set-RyokuProfile $greet) { Write-Ok $pf }
}

# ------------------------------------------------------------ Ryoku Settings shortcut
Invoke-Stage 'Ryoku Settings' {
    $lnk = Join-Path ([Environment]::GetFolderPath('Programs')) 'Ryoku Settings.lnk'
    $sc = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
    $sc.TargetPath = "$Root\RyokuSettings.exe"   # C# / WPF on .NET Framework 4.8, part of Windows; sources in src\RyokuSettings
    $sc.Arguments = ''
    $sc.WorkingDirectory = $Root
    $sc.IconLocation = "$Root\RyokuSettings.exe,0"
    $sc.Description = 'Ryoku Settings (Alt+,)'
    $sc.Save()
    Write-Ok "Start menu: Ryoku Settings (also Alt+, and the seal menu in the bar)"
}
}

# -------------------------------------------------------------- nvim (NvLight)
if ((-not $NoNvim -and $Full) -or $Only -contains 'nvlight') {
    Invoke-Stage 'Neovim (NvLight)' {
        $nvimDir = Join-Path $env:LOCALAPPDATA 'nvim'
        if (-not (Get-Command nvim -ErrorAction SilentlyContinue)) { Write-Warn 'nvim not on PATH - open a new terminal and run install.ps1 again'; return }
        if (Test-Path -LiteralPath $nvimDir) {
            Write-Skip "$nvimDir exists - your config is left as is (ryomat adds colors\ryoku.lua)"
        } else {
            if (-not (Get-Command git -ErrorAction SilentlyContinue)) { throw 'git not on PATH - open a new terminal and run install.ps1 again' }
            $ErrorActionPreference = 'Continue'   # git reports progress on stderr
            git clone --depth 1 https://github.com/Alt-Entros/NvLight.git $nvimDir
            $code = $LASTEXITCODE
            $ErrorActionPreference = 'Stop'
            if ($code -ne 0) { throw "git clone failed ($code)" }
            Write-Ok "NvLight -> $nvimDir"

            # personal settings with the Ryoku theme (user.lua is gitignored by NvLight)
            $example = Join-Path $nvimDir 'lua\user.example.lua'
            $user = Join-Path $nvimDir 'lua\user.lua'
            if ((Test-Path -LiteralPath $example) -and -not (Test-Path -LiteralPath $user)) {
                $txt = [IO.File]::ReadAllText($example)
                # the example ships the line commented out ("-- theme = ..."): uncomment it, keep the indent
                $themeRx = [regex]'(?m)^([ \t]*)(?:--[ \t]*)?theme\s*=\s*"[^"]*"'
                if ($themeRx.IsMatch($txt)) {
                    $txt = $themeRx.Replace($txt, '${1}theme = "ryoku"', 1)
                    [IO.File]::WriteAllText($user, $txt, $Utf8NoBom)
                    Write-Ok 'lua\user.lua with theme = "ryoku"'
                } else { $script:Notes.Add('nvim: pick the theme with <leader>th -> ryoku') }
            }

            Write-Host '     installing plugins (Lazy restore, up to 5 min)...' -ForegroundColor DarkGray
            $p = Start-Process nvim -ArgumentList '--headless', '"+Lazy! restore"', '+qa' -NoNewWindow -PassThru
            if (-not $p.WaitForExit(300000)) { $p.Kill(); Write-Warn 'plugin install timed out - it finishes on the first nvim start' }
            else { Write-Ok 'plugins installed (LSP servers come via Mason on the first start)' }

        }

        # nvim-treesitter (main) needs the tree-sitter CLI. NvLight asks Mason for it in the background, but that does
        # not always happen, and without it there are no parsers at all - so install it here, synchronously.
        $data = Join-Path $env:LOCALAPPDATA 'nvim-data'
        if ((Test-Path (Join-Path $data 'lazy\mason.nvim')) -and -not (Test-Path (Join-Path $data 'mason\bin\tree-sitter.cmd'))) {
            Write-Host '     tree-sitter CLI via Mason...' -ForegroundColor DarkGray
            $p = Start-Process nvim -ArgumentList '--headless', '"+MasonInstall tree-sitter-cli"', '+qa' -NoNewWindow -PassThru
            if ($p.WaitForExit(300000) -and (Test-Path (Join-Path $data 'mason\bin\tree-sitter.cmd'))) {
                Write-Ok 'tree-sitter CLI installed (parsers build on the first nvim start)'
            } else { Write-Warn 'tree-sitter CLI not installed - in nvim: :MasonInstall tree-sitter-cli' }
        }

        if (Test-Admin) {
            # files made by an elevated process belong to Administrators; git would call them "dubious" later
            foreach ($d in $nvimDir, $data) {
                if (Test-Path -LiteralPath $d) { & icacls.exe $d /setowner "$env:USERDOMAIN\$env:USERNAME" /T /C /Q | Out-Null }
            }
        }
    }
}

# ------------------------------------------------------------------- 6. configs
if ($Full) {
Invoke-Stage 'Configs (ryomat)' {
    $applyArgs = @{}
    if ($Wallpaper) {
        if (-not (Test-Path -LiteralPath $Wallpaper)) { throw "wallpaper not found: $Wallpaper" }
        $applyArgs.Wallpaper = (Resolve-Path -LiteralPath $Wallpaper).Path
    }
    & (Join-Path $Root 'apply.ps1') @applyArgs
}

# -------------------------------------------------- 7. Explorer / WE / system font
Invoke-Stage 'Explorer theme (Windhawk)' {
    if (-not (Test-Path 'C:\Program Files\Windhawk\windhawk.exe')) { Write-Skip 'Windhawk not installed'; return }
    if (Test-Path 'HKLM:\SOFTWARE\Windhawk\Engine\Mods\windows-11-file-explorer-styler') {
        Write-Host '     writing the theme into the mod (UAC prompt)...' -ForegroundColor DarkGray
        & (Join-Path $Root 'windhawk-explorer.ps1')
        if ($LASTEXITCODE -ne 0) { throw 'windhawk-explorer.ps1 failed' }
    } else {
        Write-Warn 'mod not installed yet (Windhawk has no API to install mods)'
        $script:Notes.Add('Explorer: Windhawk -> Explore -> "Windows 11 File Explorer Styler" -> Install, then .\windhawk-explorer.ps1')
    }
}
}

if ($WallpaperEngine -and $Full) {
    Invoke-Stage 'Wallpaper Engine' {
        & (Join-Path $Root 'wallpaper-engine.ps1') -Force
        if (-not $NoAutostart) { & (Join-Path $Root 'wallpaper-engine.ps1') -Autostart }
    }
}

if ($SystemFont -and $Full) {
    Invoke-Stage 'System font' {
        $sf = Join-Path $Root 'system-font.ps1'
        $p = Start-Process powershell.exe -Verb RunAs -Wait -PassThru -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$sf`"", '-State', "`"$State`"")
        if ($p.ExitCode -ne 0) { throw "system-font.ps1 exit code $($p.ExitCode)" }
        $script:Notes.Add('System font: sign out and back in to see Space Grotesk')
    }
}

# ----------------------------------------------------------------- 8. autostart
$glaze = 'C:\Program Files\glzr.io\GlazeWM\glazewm.exe'
if (-not (Test-Path $glaze)) {
    # the glazewm on PATH is the CLI in ...\GlazeWM\cli\, which does not start the WM
    $cli = (Get-Command glazewm -ErrorAction SilentlyContinue).Source
    if ($cli) { $glaze = Join-Path (Split-Path (Split-Path $cli)) 'glazewm.exe' }
}
if (-not $NoAutostart -and $Full) {
    Invoke-Stage 'Autostart' {
        if (-not (Test-Path $glaze)) { throw 'GlazeWM not found' }
        # Not the Run key: glazewm.exe has uiAccess="true" in its manifest, so a plain CreateProcess (what Explorer
        # uses for Run entries) fails with "requires elevation" and Windows silently skips it at logon.
        # A Startup-folder shortcut goes through ShellExecute, which handles uiAccess apps.
        Remove-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name 'GlazeWM' -ErrorAction SilentlyContinue
        $lnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'GlazeWM.lnk'
        $sc = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
        $sc.TargetPath = $glaze
        $sc.Arguments = 'start'
        $sc.WorkingDirectory = Split-Path $glaze
        $sc.Description = 'Ryoku: GlazeWM (starts YASB)'
        $sc.Save()
        $approved = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder' -Name 'GlazeWM.lnk' -ErrorAction SilentlyContinue).'GlazeWM.lnk'
        if ($approved -and $approved[0] -ne 2) { Write-Warn 'GlazeWM is turned off in Settings -> Apps -> Startup - turn it back on there' }
        Write-Ok 'GlazeWM starts at logon via the Startup folder (it launches YASB itself)'
        & (Join-Path $Root 'modules\game-mode\game-mode.ps1') -Autostart
        # double space -> period, a taskbar that stays down on notifications (switches: Ryoku Settings -> Windows)
        . (Join-Path $Root 'lib\autostart.ps1'); Start-RyokuAgent
        # the VPN widget's agent (companion of Hiddify; also clears out the old Ryoku Xray)
        if (Test-Path 'C:\Program Files\Hiddify\Hiddify.exe') { & (Join-Path $Root 'modules\vpn\vpn.ps1') install }
    }
}

Restart-Explorer

if ($Start -and (Test-Path $glaze) -and -not (Get-Process glazewm -ErrorAction SilentlyContinue)) {
    Start-AsUser $glaze 'start'
    Write-Ok 'GlazeWM started'
}

# -------------------------------------------------------------------- summary
Write-Host ''
if ($script:Failed.Count) {
    Write-Host 'Finished with problems:' -ForegroundColor Yellow
    foreach ($f in $script:Failed) { Write-Host "  x  $f" -ForegroundColor Yellow }
    Write-Host "Fix them and run .\install.ps1 again - finished parts are skipped. Log: $log"
} else {
    Write-Host 'Ryoku is in place.' -ForegroundColor Red
}
foreach ($n in $script:Notes) { Write-Host "  -> $n" -ForegroundColor Cyan }
if ($Full) {
    if (-not $Start) { Write-Host 'Start it now with:  glazewm start' }
    Write-Host 'Alt+Enter terminal, Alt+1..9 workspaces, Alt+Q close, Alt+Shift+E exit GlazeWM.'
}
Write-Host 'Fonts or icons look wrong? Sign out and back in once.' -ForegroundColor DarkGray

try { Stop-Transcript | Out-Null } catch { }
if ($script:Failed.Count) { exit 1 }
