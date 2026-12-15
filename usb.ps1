<#
.SYNOPSIS
  Ryoku for Windows - put the rice onto a Windows installation USB, so a fresh install sets itself up.

.DESCRIPTION
  Windows Setup copies <USB>\sources\$OEM$ onto the new system by itself (no answer file needed):
    $OEM$\$1\rice\ryoku-win                     -> C:\rice\ryoku-win
    $OEM$\$1\ProgramData\...\StartUp\Ryoku setup.cmd -> starts lib\firstrun.ps1 at the first sign-in
    $OEM$\$$\Setup\Scripts\SetupComplete.cmd    -> backup: copies the same files if $1 was skipped
  At the first sign-in firstrun.ps1 waits for the internet and runs install.ps1 -Start with your
  current wallpaper and palette. A plain copy also goes to <USB>\rice for running install.cmd by hand.

  Left out (belong to this PC): backups, logs, the original Windows accent, detected games, WE state.

.PARAMETER Drive   The USB drive, e.g. F: (must contain sources\install.wim or install.esd).
.PARAMETER Remove  Take the rice back off the USB.

.EXAMPLE
  .\usb.ps1 F:
  .\usb.ps1 F: -Remove
#>
param(
    [Parameter(Mandatory, Position = 0)][string]$Drive,
    [switch]$Remove
)
$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
$usb = $Drive.TrimEnd('\', ':') + ':\'
$sources = Join-Path $usb 'sources'
if (-not ((Test-Path (Join-Path $sources 'install.wim')) -or (Test-Path (Join-Path $sources 'install.esd')) -or (Test-Path (Join-Path $sources 'install.swm')))) {
    throw "$usb is not Windows installation media (no sources\install.wim/esd)."
}
$oem = Join-Path $sources '$OEM$'
$sysDrive = Join-Path $oem '$1'
$winDir = Join-Path $oem '$$'
$startupRel = 'ProgramData\Microsoft\Windows\Start Menu\Programs\StartUp'
$plain = Join-Path $usb 'rice'

if ($Remove) {
    foreach ($p in (Join-Path $sysDrive 'rice'), (Join-Path $sysDrive "$startupRel\Ryoku setup.cmd"),
                   (Join-Path $winDir 'Setup\Scripts\rice'), (Join-Path $winDir 'Setup\Scripts\Ryoku setup.cmd'),
                   (Join-Path $winDir 'Setup\Scripts\SetupComplete.cmd'), $plain) {
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force; Write-Host "  -  $p" }
    }
    # drop now-empty folders, but never anything else that lives in $OEM$
    foreach ($d in (Join-Path $sysDrive $startupRel), (Join-Path $sysDrive 'ProgramData\Microsoft\Windows\Start Menu\Programs'),
                   (Join-Path $sysDrive 'ProgramData\Microsoft\Windows\Start Menu'), (Join-Path $sysDrive 'ProgramData\Microsoft\Windows'),
                   (Join-Path $sysDrive 'ProgramData\Microsoft'), (Join-Path $sysDrive 'ProgramData'), $sysDrive,
                   (Join-Path $winDir 'Setup\Scripts'), (Join-Path $winDir 'Setup'), $winDir, $oem) {
        if ((Test-Path -LiteralPath $d) -and -not (Get-ChildItem -LiteralPath $d -Force)) { Remove-Item -LiteralPath $d -Force }
    }
    Write-Host 'Rice removed from the USB.' -ForegroundColor Green
    return
}

$existingComplete = Join-Path $winDir 'Setup\Scripts\SetupComplete.cmd'
if ((Test-Path -LiteralPath $existingComplete) -and -not (Select-String -LiteralPath $existingComplete -Pattern 'Ryoku' -Quiet)) {
    throw "$existingComplete already exists and is not ours - not overwriting it."
}

# folder copy without what belongs to this PC (cache\vpn: agent state; cache\zapret: versions, last tune, schedule;
# cache\xray: leftovers of the old Xray)
function Copy-Rice([string]$dest) {
    $xf = @('*.bak-*', 'system-backup.json', 'install-backup.json', 'install*.log', 'install-admin.json*', 'wallpaper-engine.log',
            'start-as-user.cmd', '.wallpaper-engine-state', 'games.detected.txt', 'desktop-wallpaper.img', 'cmdpal-background.png',
            'settings-apply.ps1', 'settings-apply.log', 'settings-errors.log', 'settings-admin.json*',
            'winget-export.json', 'blapples-manifest.json*')
    # src\RyokuSettings\bin and obj: build output, RyokuSettings.exe itself sits in the root
    & robocopy.exe $Root $dest /MIR /XF @xf /XD .git xray vpn zapret bin obj /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy to $dest failed ($LASTEXITCODE)" }
    # the current wallpaper (palette source) travels along; firstrun.ps1 sets it again
    $wall = Join-Path $Root 'cache\desktop-wallpaper.img'
    if (Test-Path -LiteralPath $wall) { Copy-Item -LiteralPath $wall (Join-Path $dest 'wallpaper.jpg') -Force }
}

$launcher = @'
@echo off
rem Ryoku for Windows - first sign-in setup (put here by Windows Setup from the USB, see usb.ps1).
rem install.ps1 deletes this file once it gets admin rights; the marker covers other users.
if exist "%LOCALAPPDATA%\Ryoku\installed" exit /b 0
if not exist "%SystemDrive%\rice\ryoku-win\lib\firstrun.ps1" exit /b 0
start "Ryoku setup" powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%SystemDrive%\rice\ryoku-win\lib\firstrun.ps1"
'@

$setupComplete = @'
@echo off
rem Ryoku for Windows - runs as SYSTEM at the end of Windows Setup (see usb.ps1).
rem Normally $OEM$\$1 has already put everything in place; this only fills in what is missing.
set "SRC=%WINDIR%\Setup\Scripts"
set "SU=%ProgramData%\Microsoft\Windows\Start Menu\Programs\StartUp"
if not exist "%SystemDrive%\rice\ryoku-win\install.ps1" robocopy "%SRC%\rice" "%SystemDrive%\rice" /E /NFL /NDL /NJH /NJS >nul
if not exist "%SU%\Ryoku setup.cmd" copy /y "%SRC%\Ryoku setup.cmd" "%SU%\Ryoku setup.cmd" >nul
rd /s /q "%SRC%\rice"
del /q "%SRC%\Ryoku setup.cmd"
exit /b 0
'@

Write-Host "Ryoku -> $usb" -ForegroundColor Red
Copy-Rice (Join-Path $sysDrive 'rice\ryoku-win')
Write-Host "  +  sources\`$OEM`$\`$1\rice  (-> C:\rice on the new system)"
New-Item -ItemType Directory -Force (Join-Path $sysDrive $startupRel) | Out-Null
[IO.File]::WriteAllText((Join-Path $sysDrive "$startupRel\Ryoku setup.cmd"), $launcher, [Text.Encoding]::ASCII)
Write-Host '  +  first sign-in launcher (All Users Startup)'

$scripts = Join-Path $winDir 'Setup\Scripts'
Copy-Rice (Join-Path $scripts 'rice\ryoku-win')
[IO.File]::WriteAllText((Join-Path $scripts 'Ryoku setup.cmd'), $launcher, [Text.Encoding]::ASCII)
[IO.File]::WriteAllText((Join-Path $scripts 'SetupComplete.cmd'), $setupComplete, [Text.Encoding]::ASCII)
Write-Host '  +  SetupComplete.cmd backup copy'

Copy-Rice (Join-Path $plain 'ryoku-win')
Write-Host "  +  $plain  (to run install.cmd by hand)"

Write-Host ''
Write-Host 'Done. Install Windows from this USB as usual; at the first sign-in Ryoku sets itself up' -ForegroundColor Green
Write-Host '(it waits for the internet, asks for admin rights once). Undo: .\usb.ps1 F: -Remove'
