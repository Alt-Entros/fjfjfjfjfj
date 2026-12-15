<#
.SYNOPSIS
  Ryoku for Windows - short front for ryomat.ps1 (kept for older commands and wallpaper-engine.ps1).

  .\apply.ps1                         -> ryomat apply      (re-render with the last scheme)
  .\apply.ps1 -Wallpaper <file>       -> ryomat image <file> -SetWallpaper
  .\apply.ps1 -PaletteImage <file>    -> ryomat image <file>
  .\apply.ps1 -Signature              -> ryomat signature
  -OutDir / -Type / -Mode / -NoSystem are passed through.
#>
[CmdletBinding()]
param(
    [string]$Wallpaper,
    [string]$PaletteImage,
    [switch]$Signature,
    [string]$OutDir,
    [string]$Type,
    [string]$Mode,
    [switch]$NoSystem
)
$ErrorActionPreference = 'Stop'
$ryomat = Join-Path $PSScriptRoot 'ryomat.ps1'
$pass = @{}
if ($OutDir) { $pass.OutDir = $OutDir }
if ($Type) { $pass.Type = $Type }
if ($Mode) { $pass.Mode = $Mode }
if ($NoSystem) { $pass.NoSystem = $true }

if ($Wallpaper) { & $ryomat image $Wallpaper -SetWallpaper @pass }
elseif ($PaletteImage) { & $ryomat image $PaletteImage @pass }
elseif ($Signature) { & $ryomat signature @pass }
else { & $ryomat apply @pass }
