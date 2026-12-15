<#
.SYNOPSIS
  Builds RyokuSettings.exe (src\RyokuSettings) and RyokuAgent.exe (src\RyokuAgent) into this folder.

.DESCRIPTION
  C# on .NET Framework 4.8: part of Windows 10/11, so both exes run on a clean system as they are.
  Only the machine that builds needs the .NET SDK (winget install Microsoft.DotNet.SDK.10).
  A running Ryoku Settings window and Ryoku Agent are stopped first (their exes are locked while they run);
  the agent is started again afterwards.
#>
param([switch]$Run)
$ErrorActionPreference = 'Stop'
$env:DOTNET_CLI_TELEMETRY_OPTOUT = '1'; $env:DOTNET_NOLOGO = '1'
$dotnet = (Get-Command dotnet -ErrorAction SilentlyContinue).Source
if (-not $dotnet -and (Test-Path "$env:ProgramFiles\dotnet\dotnet.exe")) { $dotnet = "$env:ProgramFiles\dotnet\dotnet.exe" }
if (-not $dotnet) { throw '.NET SDK not found: winget install Microsoft.DotNet.SDK.10' }

$projects = @('RyokuSettings', 'RyokuAgent')
foreach ($p in $projects) {
    $proj = Join-Path $PSScriptRoot "src\$p\$p.csproj"
    & $dotnet build $proj -c Release -o (Join-Path $PSScriptRoot "src\$p\bin\publish") --nologo -v quiet
    if ($LASTEXITCODE) { throw "$p build failed ($LASTEXITCODE)" }
}

. (Join-Path $PSScriptRoot 'lib\autostart.ps1')
$agentWasRunning = [bool](Get-Process RyokuAgent -ErrorAction SilentlyContinue)
if ($agentWasRunning) { Stop-RyokuAgent }   # puts the taskbar back before it exits
Get-Process RyokuSettings -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$PSScriptRoot\*" } | ForEach-Object {
    $_.CloseMainWindow() | Out-Null; $_.WaitForExit(3000) | Out-Null; if (-not $_.HasExited) { $_.Kill() } }

foreach ($p in $projects) {
    Copy-Item (Join-Path $PSScriptRoot "src\$p\bin\publish\$p.exe") (Join-Path $PSScriptRoot "$p.exe") -Force
    $f = Get-Item (Join-Path $PSScriptRoot "$p.exe")
    Write-Host ("{0,-18} {1,5:N0} KB  {2}" -f $f.Name, ($f.Length / 1KB), $f.LastWriteTime) -ForegroundColor Green
}
if ($agentWasRunning -or (Get-ScheduledTask -TaskName 'Ryoku Agent' -ErrorAction SilentlyContinue)) { Start-RyokuAgent }
if ($Run) { Start-Process (Join-Path $PSScriptRoot 'RyokuSettings.exe') }
