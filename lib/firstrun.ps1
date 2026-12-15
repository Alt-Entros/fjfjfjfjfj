<#
.SYNOPSIS
  Ryoku for Windows - first sign-in after a fresh Windows install from a USB prepared by usb.ps1.

.DESCRIPTION
  Started by "Ryoku setup.cmd" in the All Users Startup folder, which Windows Setup put there from
  sources\$OEM$ on the USB. Waits for the internet, then runs install.ps1 -Start -ZapretStrategy auto
  (with the wallpaper carried over from the old system). install.ps1 removes the Startup launcher in its admin step;
  a marker in %LOCALAPPDATA%\Ryoku stops it from running twice for the same user.
#>
$ErrorActionPreference = 'Continue'
$Root = Split-Path $PSScriptRoot
$Marker = Join-Path $env:LOCALAPPDATA 'Ryoku\installed'
if (Test-Path -LiteralPath $Marker) { return }

try { $Host.UI.RawUI.WindowTitle = 'Ryoku setup' } catch { }
Write-Host ''
Write-Host '  Ryoku for Windows - setting up this fresh system' -ForegroundColor Red
Write-Host "  from $Root" -ForegroundColor DarkGray
Write-Host ''

# Setup copies the folder as SYSTEM; if this user cannot write into it, work from a copy in the profile
try {
    $probe = Join-Path $Root 'cache\.write-test'
    New-Item -ItemType Directory -Force (Split-Path $probe) -ErrorAction Stop | Out-Null
    Set-Content -LiteralPath $probe -Value 'x' -ErrorAction Stop
    Remove-Item -LiteralPath $probe -ErrorAction Stop
} catch {
    $copy = Join-Path $HOME 'rice\ryoku-win'
    Write-Host "  $Root is read-only for this user - using a copy in $copy" -ForegroundColor Yellow
    & robocopy.exe $Root $copy /E /NFL /NDL /NJH /NJS /NP | Out-Null
    $Root = $copy
}

# a fresh install often has no network yet (Wi-Fi not joined)
$warned = $false
while ($true) {
    try { $null = Invoke-WebRequest -Uri 'https://github.com' -Method Head -UseBasicParsing -TimeoutSec 10; break }
    catch {
        if (-not $warned) { Write-Host '  No internet yet. Connect Wi-Fi or a cable - setup continues by itself.' -ForegroundColor Yellow; $warned = $true }
        Start-Sleep -Seconds 10
    }
}
Write-Host '  Internet ok.' -ForegroundColor Green

# let the new desktop settle: App Installer (winget) registers itself in the background right after the first sign-in
Write-Host '  Waiting 30 s for Windows to finish its first-sign-in work...' -ForegroundColor DarkGray
Start-Sleep -Seconds 30

# zapret: test every strategy on this provider instead of a fixed one (falls back to general)
$install = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $Root 'install.ps1'), '-Start', '-ZapretStrategy', 'auto')
$wall = Join-Path $Root 'wallpaper.jpg'
if (Test-Path -LiteralPath $wall) { $install += @('-Wallpaper', $wall) }
& powershell.exe @install
$code = $LASTEXITCODE

Write-Host ''
if ($code -eq 0) {
    New-Item -ItemType Directory -Force (Split-Path $Marker) | Out-Null
    Set-Content -LiteralPath $Marker -Value (Get-Date -Format s)
    Write-Host '  All done. Sign out and back in once so every app picks up the new fonts and PATH.' -ForegroundColor Green
} else {
    Write-Host "  Some steps failed (see the list above). Fix them and run again:  $Root\install.cmd" -ForegroundColor Yellow
}
Read-Host '  Press Enter to close'
