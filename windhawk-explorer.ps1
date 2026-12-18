<#
.SYNOPSIS
  Ryoku for Windows - writes the Ryoku theme into the Windhawk "Windows 11 File Explorer Styler" mod.

.DESCRIPTION
  Reads %LOCALAPPDATA%\Ryoku\windhawk-explorer-styler.json (rendered by ryomat) and stores it the way
  Windhawk does: HKLM\SOFTWARE\Windhawk\Engine\Mods\<id>\Settings with flattened names
  (controlStyles[0].target, controlStyles[0].styles[1], ...), then bumps SettingsChangeTime
  so the running mod reloads. HKLM needs admin - the script asks for elevation (UAC) itself.

  The theme takes its accent from {ThemeResource SystemAccentColor}, which ryomat sets from
  the wallpaper, so this has to be run only once (or after editing the template).

.PARAMETER Reset   Clear the mod settings back to empty (the mod's defaults).
.PARAMETER Json    the rendered theme; default: the one in the state folder (handed to the elevated run as is).
#>
param([switch]$Reset, [string]$Json)

$ErrorActionPreference = 'Stop'
$ModId = 'windows-11-file-explorer-styler'
$Key = "HKLM:\SOFTWARE\Windhawk\Engine\Mods\$ModId"
if (-not $Json) {
    . (Join-Path $PSScriptRoot 'lib\state.ps1')
    $Json = Join-Path (Get-RyokuStateDir) 'windhawk-explorer-styler.json'
}

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) {
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
    if ($Reset) { $argList += '-Reset' } else { $argList += '-Json', "`"$Json`"" }
    $p = Start-Process powershell.exe -Verb RunAs -ArgumentList $argList -Wait -PassThru
    exit $p.ExitCode
}

try {
    if (-not (Test-Path $Key)) { throw "Mod '$ModId' is not installed in Windhawk." }
    if (-not $Reset -and -not (Test-Path $Json)) { throw "No $Json - run .\ryomat.ps1 first." }

    $settings = "$Key\Settings"
    if (Test-Path $settings) { Remove-Item $settings -Recurse -Force }
    New-Item $settings -Force | Out-Null

    function Set-Str([string]$name, [string]$value) { New-ItemProperty -Path $settings -Name $name -Value $value -PropertyType String -Force | Out-Null }

    if ($Reset) {
        $t = @{ theme = ''; backgroundTranslucentEffect = ''; backgroundTranslucentEffectRegion = ''
                styleConstants = @(''); controlStyles = @(@{ target = ''; styles = @('') }); themeResourceVariables = @('')
                explorerFrameContainerHeight = 0; xamlDiagnosticsHandling = 'alert' }
    } else {
        $t = [IO.File]::ReadAllText($Json, [Text.Encoding]::UTF8) | ConvertFrom-Json
    }

    Set-Str 'theme' $t.theme
    Set-Str 'backgroundTranslucentEffect' $t.backgroundTranslucentEffect
    Set-Str 'backgroundTranslucentEffectRegion' $t.backgroundTranslucentEffectRegion
    $i = 0; foreach ($c in @($t.styleConstants)) { Set-Str "styleConstants[$i]" $c; $i++ }
    $i = 0
    foreach ($cs in @($t.controlStyles)) {
        Set-Str "controlStyles[$i].target" $cs.target
        $j = 0; foreach ($s in @($cs.styles)) { Set-Str "controlStyles[$i].styles[$j]" $s; $j++ }
        $i++
    }
    $i = 0; foreach ($v in @($t.themeResourceVariables)) { Set-Str "themeResourceVariables[$i]" $v; $i++ }
    New-ItemProperty -Path $settings -Name 'explorerFrameContainerHeight' -Value ([int]$t.explorerFrameContainerHeight) -PropertyType DWord -Force | Out-Null
    Set-Str 'xamlDiagnosticsHandling' $t.xamlDiagnosticsHandling

    # tell the running mod to reload its settings
    $now = [int][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    Set-ItemProperty -Path $Key -Name 'SettingsChangeTime' -Value $now -Type DWord
    Write-Host 'Ryoku theme written to the File Explorer Styler mod.' -ForegroundColor Green
    exit 0
} catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    Start-Sleep -Seconds 5
    exit 1
}
