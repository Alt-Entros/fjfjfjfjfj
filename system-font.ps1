#Requires -RunAsAdministrator
<#
.SYNOPSIS
  Ryoku for Windows - replace the Windows UI font (Segoe UI) with Space Grotesk. Optional, run it yourself.

.DESCRIPTION
  Windows has no setting for the system font, so this uses the well-known
  FontSubstitutes trick:
    1. installs Space Grotesk for all users (C:\Windows\Fonts),
    2. hides the "Segoe UI" registry entries and maps "Segoe UI" -> Space Grotesk.
  Affects classic Win32 UI: dialogs, menus, Explorer's file list and context menus,
  Control Panel, many apps. Windows 11 XAML parts (Start, Settings, the Explorer
  address bar/command bar) use "Segoe UI Variable" and mostly stay as they are.
  Icons (Segoe Fluent Icons / MDL2 / Symbol / Emoji) are left untouched.

  Both registry keys are exported to %LOCALAPPDATA%\Ryoku before any change; -Revert imports them back.
  Sign out (or reboot) after either step.

.EXAMPLE
  # in an elevated PowerShell:
  .\system-font.ps1
  .\system-font.ps1 -Revert
#>
param(
    [switch]$Revert,
    [string]$Font = 'Space Grotesk',
    [string]$State   # the user's state folder (install.ps1 / Ryoku Settings hand it over: elevated runs may be another account)
)
$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
if ($State) { $env:RYOKU_STATE = $State }
. (Join-Path $Root 'lib\state.ps1')
$Backup = Get-RyokuStateDir
$SubsKey = 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\FontSubstitutes'
$FontsKey = 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts'
$SubsReg = Join-Path $Backup 'system-font-substitutes.reg'
$FontsReg = Join-Path $Backup 'system-font-fonts.reg'

if ($Revert) {
    if (-not (Test-Path $SubsReg) -or -not (Test-Path $FontsReg)) { throw "No backup in $Backup - nothing to revert." }
    & reg.exe import $FontsReg | Out-Null
    # reg import only adds/overwrites: drop our mapping first, then bring back the original one (if any)
    Remove-ItemProperty -Path "Registry::$SubsKey" -Name 'Segoe UI' -ErrorAction SilentlyContinue
    & reg.exe import $SubsReg | Out-Null
    Write-Host 'Segoe UI restored. Sign out or reboot to see it.' -ForegroundColor Green
    return
}

# 1. Font for all users (FontSubstitutes is read by system processes too)
$userFonts = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts'
$file = Get-ChildItem $userFonts -Filter 'SpaceGrotesk*.ttf' -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $file) { throw 'Space Grotesk not found - run install.ps1 first (it installs the fonts).' }
$dest = Join-Path $env:WINDIR "Fonts\$($file.Name)"
if (-not (Test-Path $dest)) { Copy-Item $file.FullName $dest }
Set-ItemProperty -Path "Registry::$FontsKey" -Name "$Font (TrueType)" -Value $file.Name

# 2. Backup, then substitute
New-Item -ItemType Directory -Force $Backup | Out-Null
if (-not (Test-Path $SubsReg)) { & reg.exe export $SubsKey $SubsReg /y | Out-Null }
if (-not (Test-Path $FontsReg)) { & reg.exe export $FontsKey $FontsReg /y | Out-Null }

$segoe = 'Segoe UI (TrueType)', 'Segoe UI Bold (TrueType)', 'Segoe UI Bold Italic (TrueType)', 'Segoe UI Italic (TrueType)',
         'Segoe UI Light (TrueType)', 'Segoe UI Semibold (TrueType)', 'Segoe UI Semilight (TrueType)',
         'Segoe UI Black (TrueType)', 'Segoe UI Black Italic (TrueType)', 'Segoe UI Light Italic (TrueType)',
         'Segoe UI Semibold Italic (TrueType)', 'Segoe UI Semilight Italic (TrueType)'
$props = Get-ItemProperty -Path "Registry::$FontsKey"
foreach ($n in $segoe) { if ($props.PSObject.Properties[$n]) { Set-ItemProperty -Path "Registry::$FontsKey" -Name $n -Value '' } }
Set-ItemProperty -Path "Registry::$SubsKey" -Name 'Segoe UI' -Value $Font

Write-Host "Segoe UI -> $Font. Sign out or reboot to apply. Undo: .\system-font.ps1 -Revert" -ForegroundColor Green
