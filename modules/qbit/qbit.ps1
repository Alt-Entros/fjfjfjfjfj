<#
.SYNOPSIS
  Ryoku qBittorrent - qBittorrent in Docker (docker compose), downloads to D:\downloded.

.DESCRIPTION
  .\modules\qbit\qbit.ps1 install     copy modules\qbit\docker-compose.yml to the project folder, create the download folder (no admin)
  .\modules\qbit\qbit.ps1 up          start it: Docker Desktop first if it is not running, then docker compose up -d
  .\modules\qbit\qbit.ps1 down        stop and remove the container (settings and downloads stay)
  .\modules\qbit\qbit.ps1 restart     down + up
  .\modules\qbit\qbit.ps1 update      pull the newest image and recreate the container
  .\modules\qbit\qbit.ps1 status      container state and the web UI address
  .\modules\qbit\qbit.ps1 open        web UI in the browser (http://localhost:8080)
  .\modules\qbit\qbit.ps1 password    the temporary admin password from the log (until you set your own in the web UI)
  .\modules\qbit\qbit.ps1 logs        last lines of the container log

  The template is ryoku-win\modules\qbit\docker-compose.yml. install copies it to -Dir and never overwrites a copy you
  have edited (pass -Force for that). Settings and the torrent list live in -Dir\config.
  Docker Desktop itself comes from install.ps1 (key "docker"; it also turns on WSL, which needs one reboot).
#>
param(
    [Parameter(Position = 0)]
    [ValidateSet('install', 'up', 'start', 'down', 'stop', 'restart', 'update', 'status', 'open', 'password', 'logs')]
    [string]$Command = 'status',
    [string]$Dir = (Join-Path $env:USERPROFILE 'Project\downlader\qbit'),
    [string]$Downloads = 'D:\downloded',
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$Template = Join-Path $PSScriptRoot 'docker-compose.yml'
$Compose = Join-Path $Dir 'docker-compose.yml'
$WebUi = 'http://localhost:8080'
$DockerDesktop = Join-Path $env:ProgramFiles 'Docker\Docker\Docker Desktop.exe'

function Write-Ok([string]$t) { Write-Host "  +  $t" -ForegroundColor Green }
function Write-Skip([string]$t) { Write-Host "  =  $t" -ForegroundColor DarkGray }
function Write-Warn([string]$t) { Write-Host "  !  $t" -ForegroundColor Yellow }

function Get-Docker {
    $c = Get-Command docker -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    $p = Join-Path $env:ProgramFiles 'Docker\Docker\resources\bin\docker.exe'   # freshly installed: not on this session's PATH yet
    if (Test-Path -LiteralPath $p) { return $p }
    return $null
}

# Windows PowerShell turns a native program's stderr into errors under 'Stop' - relax it for docker calls
function Invoke-Docker {
    $docker = Get-Docker
    if (-not $docker) { throw 'Docker is not installed: .\install.ps1 -Only docker (then reboot once for WSL)' }
    $ErrorActionPreference = 'Continue'
    & $docker @args
    $script:DockerExit = $LASTEXITCODE
}

function Test-Engine {
    $docker = Get-Docker
    if (-not $docker) { return $false }
    $ErrorActionPreference = 'Continue'
    $null = & $docker info --format '{{.ServerVersion}}' 2>$null
    return ($LASTEXITCODE -eq 0)
}

# Docker Desktop takes a while to bring its engine up after logon or a cold start
function Start-Engine([int]$TimeoutSec = 240) {
    if (Test-Engine) { return }
    if (-not (Test-Path -LiteralPath $DockerDesktop)) { throw 'Docker Desktop is not installed: .\install.ps1 -Only docker (then reboot once for WSL)' }
    if (-not (Get-Process 'Docker Desktop' -ErrorAction SilentlyContinue)) {
        Write-Host '     starting Docker Desktop...' -ForegroundColor DarkGray
        Start-Process -FilePath $DockerDesktop
    } else {
        Write-Host '     waiting for the Docker engine...' -ForegroundColor DarkGray
    }
    $until = (Get-Date).AddSeconds($TimeoutSec)
    while ((Get-Date) -lt $until) {
        Start-Sleep -Seconds 3
        if (Test-Engine) { Write-Ok 'Docker engine is up'; return }
    }
    throw "the Docker engine did not start in $TimeoutSec s - open Docker Desktop and look (first run: accept its terms; after installing: reboot once)"
}

function Install-Qbit {
    New-Item -ItemType Directory -Force $Dir | Out-Null
    New-Item -ItemType Directory -Force (Join-Path $Dir 'config') | Out-Null
    $tpl = [IO.File]::ReadAllText($Template)
    if (-not (Test-Path -LiteralPath $Compose)) {
        Copy-Item -LiteralPath $Template -Destination $Compose
        Write-Ok "docker-compose.yml -> $Dir"
    } elseif ([IO.File]::ReadAllText($Compose) -eq $tpl) {
        Write-Skip "docker-compose.yml in $Dir is current"
    } elseif ($Force) {
        Copy-Item -LiteralPath $Compose -Destination "$Compose.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
        Copy-Item -LiteralPath $Template -Destination $Compose -Force
        Write-Ok "docker-compose.yml replaced (old one kept as .bak)"
    } else {
        Write-Warn "docker-compose.yml in $Dir differs from the Ryoku template - left as is (-Force to replace)"
    }
    if (-not (Test-Path -LiteralPath (Split-Path -Qualifier $Downloads))) { throw "drive $(Split-Path -Qualifier $Downloads) not found - downloads cannot go to $Downloads" }
    if (Test-Path -LiteralPath $Downloads) { Write-Skip "downloads folder $Downloads exists" }
    else { New-Item -ItemType Directory -Force $Downloads | Out-Null; Write-Ok "downloads folder $Downloads" }
}

function Get-QbitPassword {
    $log = (Invoke-Docker logs qbittorrent 2>&1 | Out-String)
    $m = [regex]::Matches($log, 'temporary password is provided for this session:\s*(\S+)')
    if ($m.Count) { return $m[$m.Count - 1].Groups[1].Value }
    return $null
}

function Show-Status {
    if (-not (Get-Docker)) { Write-Warn 'Docker is not installed'; return }
    if (-not (Test-Engine)) { Write-Warn 'Docker engine is not running (.\modules\qbit\qbit.ps1 up starts it)'; return }
    $state = (Invoke-Docker inspect -f '{{.State.Status}}' qbittorrent 2>$null | Out-String).Trim()
    if (-not $state -or $script:DockerExit) { Write-Warn 'qbittorrent container does not exist (.\modules\qbit\qbit.ps1 up)'; return }
    Write-Host "  qbittorrent: $state" -ForegroundColor $(if ($state -eq 'running') { 'Green' } else { 'Yellow' })
    Write-Host "  web UI:      $WebUi   (user admin)"
    Write-Host "  downloads:   $Downloads"
    Write-Host "  compose:     $Compose"
}

function Invoke-Compose {
    if (-not (Test-Path -LiteralPath $Compose)) { Install-Qbit }
    Push-Location $Dir
    try { Invoke-Docker compose @args } finally { Pop-Location }
    if ($script:DockerExit) { throw "docker compose $($args -join ' ') failed (exit $script:DockerExit)" }
}

switch ($Command) {
    'install' { Install-Qbit }
    { $_ -in 'up', 'start' } {
        Install-Qbit
        Start-Engine
        Invoke-Compose up -d
        Write-Ok "qBittorrent: $WebUi  (user admin)"
        Start-Sleep -Seconds 3
        $pw = Get-QbitPassword
        if ($pw) { Write-Host "     temporary password: $pw   (set your own: Tools -> Options -> Web UI)" -ForegroundColor Cyan }
    }
    { $_ -in 'down', 'stop' } { if (Test-Engine) { Invoke-Compose down; Write-Ok 'qBittorrent stopped' } else { Write-Skip 'Docker engine is not running - nothing to stop' } }
    'restart' { Start-Engine; Invoke-Compose down; Invoke-Compose up -d; Write-Ok "qBittorrent restarted: $WebUi" }
    'update'  { Start-Engine; Invoke-Compose pull; Invoke-Compose up -d; Write-Ok 'qBittorrent on the newest image' }
    'status'  { Show-Status }
    'open'    { Start-Process $WebUi }
    'password' {
        if (-not (Test-Engine)) { throw 'Docker engine is not running (.\modules\qbit\qbit.ps1 up)' }
        $pw = Get-QbitPassword
        if ($pw) { Write-Host "temporary password: $pw   (user admin)" }
        else { Write-Host 'no temporary password in the log: you have set your own (forgot it? delete config\qBittorrent\qBittorrent.conf''s WebUI\Password_PBKDF2 line and .\modules\qbit\qbit.ps1 restart)' }
    }
    'logs'    { Invoke-Docker logs --tail 60 qbittorrent }
}
