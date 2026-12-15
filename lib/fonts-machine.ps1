# Ryoku for Windows - install the Ryoku fonts for all users (C:\Windows\Fonts + HKLM).
# install.ps1 puts them in the per-user font folder first; YASB (Qt) does not see per-user fonts,
# so its Nerd Font icons came out as boxes. This copies the same files machine-wide.
# usage: powershell -File lib\fonts-machine.ps1      (asks UAC itself when not elevated)
param([switch]$Elevated)
$ErrorActionPreference = 'Stop'

$UserDir = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts'
$SysDir = Join-Path $env:WINDIR 'Fonts'
$RegKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts'
$Patterns = 'SpaceGrotesk*', 'Fraunces*', 'NotoSansJP*', 'SpaceMonoNerdFont*'

function Get-RyokuFontFiles {
    @(foreach ($p in $Patterns) { Get-ChildItem -LiteralPath $UserDir -Filter $p -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in '.ttf', '.otf' } })
}
function Get-MissingFontFiles { @(Get-RyokuFontFiles | Where-Object { -not (Test-Path -LiteralPath (Join-Path $SysDir $_.Name)) }) }

$missing = Get-MissingFontFiles
if (-not $missing.Count) { Write-Host '  -  fonts already installed for all users'; exit 0 }

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) {
    # the elevated copy reads the same per-user folder: pass it along (an admin account switch would change LOCALAPPDATA)
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', "`$env:LOCALAPPDATA = '$($env:LOCALAPPDATA -replace "'", "''")'; & '$($PSCommandPath -replace "'", "''")' -Elevated; exit `$LASTEXITCODE")
    try { $p = Start-Process powershell.exe -Verb RunAs -Wait -PassThru -WindowStyle Hidden -ArgumentList $a }
    catch { throw 'admin rights were not granted - fonts stay per-user (YASB icons may show as boxes)' }
    if ($p.ExitCode -ne 0) { throw "fonts-machine.ps1 failed (exit $($p.ExitCode))" }
    $left = Get-MissingFontFiles
    if ($left.Count) { throw "not installed for all users: $(($left | ForEach-Object Name) -join ', ')" }
    Write-Host "  ok  $($missing.Count) font files installed for all users"
    exit 0
}

Add-Type -AssemblyName System.Drawing
if (-not ('Ryoku.FontApiM' -as [type])) {
    Add-Type -Name FontApiM -Namespace Ryoku -MemberDefinition @'
[DllImport("gdi32.dll", CharSet = CharSet.Unicode)] public static extern int AddFontResource(string file);
[DllImport("user32.dll")] public static extern bool PostMessage(System.IntPtr hWnd, uint msg, System.IntPtr w, System.IntPtr l);
'@
}
foreach ($f in $missing) {
    $dest = Join-Path $SysDir $f.Name
    Copy-Item -LiteralPath $f.FullName -Destination $dest -Force
    $pfc = New-Object System.Drawing.Text.PrivateFontCollection
    try { $pfc.AddFontFile($dest); $family = $pfc.Families[0].Name } catch { $family = $f.BaseName } finally { $pfc.Dispose() }
    $type = if ($f.Extension -eq '.otf') { 'OpenType' } else { 'TrueType' }
    Set-ItemProperty -Path $RegKey -Name "$family $($f.BaseName) ($type)" -Value $f.Name   # file name only: it is in C:\Windows\Fonts
    [void][Ryoku.FontApiM]::AddFontResource($dest)
}
[void][Ryoku.FontApiM]::PostMessage([IntPtr]0xffff, 0x001D, [IntPtr]::Zero, [IntPtr]::Zero)   # WM_FONTCHANGE
Write-Host "  ok  $($missing.Count) font files installed for all users"
