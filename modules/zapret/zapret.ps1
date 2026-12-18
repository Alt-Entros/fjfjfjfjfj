<#
.SYNOPSIS
  Ryoku for Windows - zapret helper: keeps Flowseal/zapret-discord-youtube up to date and picks the strategy that works here.

.DESCRIPTION
  status    what is installed, what is running (no admin)
  check     ask GitHub for the latest version, change nothing (no admin)
  update    put the latest release into C:\zapret, keep the user lists, ipset mode and game filter,
            recreate the service with the same strategy (admin)
  tune      test every general*.bat against utils\targets.txt (YouTube, Discord, Google, Cloudflare)
            and run the best one as the service; zapret is off for the 2-3 minutes it takes (admin)
  auto      what the scheduled task runs: -Update installs a new version, -Strategy checks the running
            strategy and tunes again only when something stopped opening (admin / SYSTEM)
  schedule  -Update and/or -Strategy: register the "Ryoku zapret" task (SYSTEM, at logon and daily);
            neither = remove the task (admin)
  on / off  turn zapret on (starts with Windows, runs now) or off (stopped, does not start with Windows);
            update and tune keep it off until it is turned on again (admin)
  Without admin rights the script asks UAC itself. Progress and results: %LOCALAPPDATA%\Ryoku\zapret\state.json
  (Ryoku Settings -> zapret shows them), log: %LOCALAPPDATA%\Ryoku\zapret\zapret.log.

.PARAMETER Force  update: reinstall even when the version is the same.
.PARAMETER Dir    zapret folder; default: where the service points, else C:\zapret.
.PARAMETER State  internal: the user's state folder, handed to the elevated and the SYSTEM (task) run.

.EXAMPLE
  .\modules\zapret\zapret.ps1 tune
  .\modules\zapret\zapret.ps1 update
  .\modules\zapret\zapret.ps1 schedule -Update -Strategy
#>
param(
    [Parameter(Position = 0)][ValidateSet('status', 'check', 'update', 'tune', 'auto', 'schedule', 'on', 'off')][string]$Command = 'status',
    [switch]$Update,
    [switch]$Strategy,
    [switch]$Force,
    [string]$Dir,
    [string]$State
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Root = Split-Path (Split-Path $PSScriptRoot)   # modules\zapret -> the rice
if ($State) { $env:RYOKU_STATE = $State }
. (Join-Path $Root 'lib\state.ps1')
$State = Get-RyokuStateDir
$StateDir = Join-Path $State 'zapret'
New-Item -ItemType Directory -Force $StateDir | Out-Null
$StateFile = Join-Path $StateDir 'state.json'
$ScheduleFile = Join-Path $StateDir 'schedule.json'
$LogFile = Join-Path $StateDir 'zapret.log'
$TaskName = 'Ryoku zapret'
$Curl = Join-Path $env:WINDIR 'System32\curl.exe'
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

. (Join-Path $PSScriptRoot 'zapret-lib.ps1')
if (-not $Dir) { $Dir = Get-ZapretDir }
$Dir = $Dir.TrimEnd('\')

function Test-Admin {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
function Get-Now { return (Get-Date).ToString('s') }

# ======================================================================= state
# one small JSON the settings window polls: version, latest, progress, last tune, last message
function Read-ZState {
    $h = [ordered]@{}
    if (Test-Path -LiteralPath $StateFile) {
        try {
            $o = [IO.File]::ReadAllText($StateFile, [Text.Encoding]::UTF8) | ConvertFrom-Json
            foreach ($p in $o.PSObject.Properties) { $h[$p.Name] = $p.Value }
        } catch { }
    }
    return $h
}
function Save-ZState([hashtable]$changes) {
    $h = Read-ZState
    foreach ($k in $changes.Keys) { $h[$k] = $changes[$k] }
    $json = $h | ConvertTo-Json -Depth 6
    $tmp = "$StateFile.tmp"
    for ($i = 0; $i -lt 5; $i++) {   # the window may be reading it right now
        try {
            [IO.File]::WriteAllText($tmp, $json, $Utf8NoBom)
            Move-Item -LiteralPath $tmp -Destination $StateFile -Force
            return
        } catch { Start-Sleep -Milliseconds 150 }
    }
    Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
}
function Set-Progress([string]$text) {
    Save-ZState @{ progress = $text }
    Write-Host "  .  $text" -ForegroundColor DarkGray
}
function Set-Result([string]$text, [bool]$ok = $true) {
    Save-ZState @{ message = $text; messageOk = $ok; messageAt = (Get-Now) }
    if ($ok) { Write-Ok $text } else { Write-Warn $text }
}

# ===================================================================== probing
function Get-ZapretTargets {
    $t = New-Object System.Collections.Generic.List[object]
    $f = Join-Path $Dir 'utils\targets.txt'   # maintained upstream, the user may add own lines
    if (Test-Path -LiteralPath $f) {
        foreach ($l in Get-Content -LiteralPath $f) {
            if ($l -match '^\s*(\w+)\s*=\s*"(https?://[^"]+)"') { $t.Add([pscustomobject]@{ Name = $Matches[1]; Url = $Matches[2] }) }
        }
    }
    if (-not $t.Count) {
        $def = [ordered]@{ DiscordMain = 'https://discord.com'; DiscordGateway = 'https://gateway.discord.gg'; DiscordCDN = 'https://cdn.discordapp.com'
                           YouTubeWeb = 'https://www.youtube.com'; YouTubeImage = 'https://i.ytimg.com'; YouTubeVideoRedirect = 'https://redirector.googlevideo.com' }
        foreach ($kv in $def.GetEnumerator()) { $t.Add([pscustomobject]@{ Name = $kv.Key; Url = $kv.Value }) }
    }
    return $t.ToArray()
}

# every target twice (TLS as negotiated, then TLS 1.2 only), all in parallel. A check passes when curl gets a
# complete answer. GET of the first 64 KB rather than HEAD: blocking that freezes a connection after 16-20 KB passes a HEAD.
function Invoke-Probe($targets, [int]$timeout = 6) {
    $jobs = New-Object System.Collections.Generic.List[object]
    foreach ($t in $targets) {
        foreach ($v in @('', '--tlsv1.2 --tls-max 1.2')) {
            if ($v -and $t.Url -notlike 'https:*') { continue }
            $psi = New-Object System.Diagnostics.ProcessStartInfo $Curl
            $psi.Arguments = "-s -o NUL -r 0-65535 -m $timeout --connect-timeout 4 $v -w ""%{http_code} %{time_total}"" ""$($t.Url)"""
            $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true
            $proc = [System.Diagnostics.Process]::Start($psi)
            $jobs.Add([pscustomobject]@{ Name = $t.Name; Tls = $(if ($v) { '1.2' } else { 'auto' }); P = $proc; Out = $proc.StandardOutput.ReadToEndAsync() })
        }
    }
    $ok = 0; $ms = 0.0; $failed = @()
    foreach ($j in $jobs) {
        $exited = $j.P.WaitForExit(($timeout + 4) * 1000)
        if (-not $exited) { try { $j.P.Kill() } catch { } }
        $out = ''
        if ($exited) { try { if ($j.Out.Wait(2000)) { $out = $j.Out.Result } } catch { } }
        $pass = $false
        if ($exited -and $j.P.ExitCode -eq 0 -and $out -match '^([1-9]\d\d)\s+([\d.,]+)') {
            $pass = $true; $ms += [double]($Matches[2] -replace ',', '.') * 1000
        }
        if ($pass) { $ok++ } else { $failed += "$($j.Name)/$($j.Tls)"; $ms += $timeout * 1000 }
        $j.P.Dispose()
    }
    return [pscustomobject]@{ Score = $ok; Max = $jobs.Count; Ms = [int]$ms; Failed = $failed }
}

# ======================================================================== tune
# -MustBeat: the score the running strategy already has; a candidate has to be better to replace it
function Invoke-Tune([int]$MustBeat = -1) {
    $all = @(Get-ZapretStrategies $Dir)
    if (-not $all.Count) { throw "no general*.bat strategies in $Dir" }
    Test-ZapretFiles $Dir
    Initialize-ZapretUserLists $Dir
    $targets = Get-ZapretTargets
    $svc = Get-Service zapret -ErrorAction SilentlyContinue
    $wasRunning = [bool]($svc -and $svc.Status -eq 'Running')
    $current = Get-ZapretCurrent
    $winws = Join-Path $Dir 'bin\winws.exe'
    $chosen = $null
    Save-ZState @{ running = 'tune' }
    try {
        Set-Progress 'проверка без zapret'
        Stop-ZapretAll
        $base = Invoke-Probe $targets
        Write-Host ("  without zapret: {0}/{1}  failed: {2}" -f $base.Score, $base.Max, ($base.Failed -join ' '))
        if ($base.Score -ge $base.Max) {
            Set-Result 'Всё открывается и без zapret (включён VPN?) - стратегию не трогаю' $false
            return
        }
        $results = New-Object System.Collections.Generic.List[object]
        $i = 0
        foreach ($s in $all) {
            $i++
            Set-Progress "$i/$($all.Count) · $s"
            try { $a = Get-ZapretWinwsArgs $Dir $s } catch { Write-Warn "$($s): $($_.Exception.Message)"; continue }
            $p = Start-Process -FilePath $winws -ArgumentList $a -WorkingDirectory (Split-Path $winws) -WindowStyle Hidden -PassThru
            Start-Sleep -Milliseconds 1500   # WinDivert is up by now
            if ($p.HasExited) {
                Write-Warn "$($s): winws exited with $($p.ExitCode)"
                $results.Add([pscustomobject]@{ n = $s; s = -1; ms = 0 }); continue
            }
            $r = Invoke-Probe $targets
            Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
            [void]$p.WaitForExit(5000)
            Start-Sleep -Milliseconds 300
            Write-Host ("  {0,-34} {1,2}/{2}  {3,6} ms  {4}" -f $s, $r.Score, $r.Max, $r.Ms, ($r.Failed -join ' '))
            $results.Add([pscustomobject]@{ n = $s; s = $r.Score; ms = $r.Ms })
        }
        # most checks passed; on a tie keep the current one (no churn), then the faster one
        $best = $results | Where-Object { $_.s -ge 0 } |
            Sort-Object @{ e = { $_.s }; Descending = $true }, @{ e = { if ($_.n -eq $current) { 0 } else { 1 } } }, @{ e = { $_.ms } } |
            Select-Object -First 1
        $max = $base.Max
        Save-ZState @{ tune = @{ at = (Get-Now); baseline = $base.Score; max = $max; best = "$($best.n)"; score = [int]$best.s; results = $results.ToArray() } }
        $floor = [math]::Max($base.Score, $MustBeat)
        if (-not $best -or $best.s -le $floor) {
            $what = if ($current) { "оставляю $current" } else { 'служба не создана' }
            Set-Result "Ни одна стратегия не помогла лучше ($([int]$best.s)/$max, без zapret $($base.Score)/$max) - $what" $false
            return
        }
        $chosen = "$($best.n)"
        Install-ZapretService $Dir $chosen -Force
        $txt = if ($chosen -eq $current) { "Стратегия $chosen и так лучшая" } else { "Стратегия: $chosen" }
        if (Test-ZapretDisabled) { $txt += ' · zapret выключен, включи переключателем' }
        Set-Result "$txt · $($best.s)/$max проверок"
    } finally {
        if (-not $chosen -and $wasRunning) { Start-Service zapret -ErrorAction SilentlyContinue }
        Save-ZState @{ running = $null; progress = $null }
    }
}

# ====================================================================== update
function Get-ZapretLatest {
    $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$ZapretRepo/releases/latest" -UseBasicParsing -TimeoutSec 20 -Headers @{ 'User-Agent' = 'ryoku-zapret' }
    $ver = "$($rel.tag_name)" -replace '^v', ''
    Save-ZState @{ latest = $ver; checked = (Get-Now); version = (Get-ZapretLocalVersion $Dir) }
    return [pscustomobject]@{ Version = $ver; Zip = ($rel.assets | Where-Object { $_.name -like '*.zip' } | Select-Object -First 1) }
}

function Get-WithRetry([string]$Url, [string]$OutFile) {
    for ($i = 1; $i -le 3; $i++) {
        try { Invoke-WebRequest -Uri $Url -OutFile $OutFile -UseBasicParsing -UserAgent 'ryoku-zapret'; return }
        catch { if ($i -eq 3) { throw "download failed: $Url ($($_.Exception.Message))" }; Start-Sleep -Seconds (2 * $i) }
    }
}

# returns @{ Updated; Retune } - Retune when the strategy the service ran is gone from the new release
function Invoke-Update {
    if ($Dir -match '\s' -or $Dir -match '[^\x00-\x7F]') { throw "zapret path must have no spaces or Cyrillic: $Dir" }
    if (-not (Test-Path -LiteralPath (Join-Path $Dir 'service.bat'))) { throw "zapret is not installed in $Dir (install.ps1 -Only zapret)" }
    $local = Get-ZapretLocalVersion $Dir
    Save-ZState @{ running = 'update' }
    try {
        Set-Progress 'проверка версии'
        $rel = Get-ZapretLatest
        if (-not $Force -and $local -and (Compare-ZapretVersion $rel.Version $local) -le 0) {
            Set-Result "zapret $local - последняя версия"
            return @{ Updated = $false; Retune = $false }
        }
        if (-not $rel.Zip) { throw 'zapret release zip not found' }
        Set-Progress "загрузка $($rel.Version)"
        $tmp = Join-Path $env:TEMP "ryoku-zapret-$(Get-Random)"
        $new = "$Dir.new"; $old = "$Dir.old"
        New-Item -ItemType Directory -Force $tmp | Out-Null
        try {
            $zf = Join-Path $tmp 'zapret.zip'
            Get-WithRetry $rel.Zip.browser_download_url $zf
            Expand-Archive -LiteralPath $zf -DestinationPath (Join-Path $tmp 'x') -Force
            $src = Get-ChildItem (Join-Path $tmp 'x') -Recurse -Filter 'service.bat' | Select-Object -First 1
            if (-not $src) { throw 'service.bat not found in the zapret archive' }
            if (Test-Path -LiteralPath $new) { Remove-Item -LiteralPath $new -Recurse -Force }
            Copy-Item -LiteralPath $src.DirectoryName -Destination $new -Recurse -Force
        } finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
        Test-ZapretFiles $new

        # what the user set up moves over: own lists, game filter / update check flags, the ipset mode
        $keep = @(Get-ChildItem -LiteralPath (Join-Path $Dir 'lists') -Filter '*-user.txt' -ErrorAction SilentlyContinue)
        $keep += @(Get-ChildItem -LiteralPath (Join-Path $Dir 'utils') -Filter '*.enabled' -ErrorAction SilentlyContinue)
        if (Test-Path -LiteralPath (Join-Path $Dir 'lists\ipset-all.txt.backup')) {
            $keep += @(Get-Item -LiteralPath (Join-Path $Dir 'lists\ipset-all.txt.backup'))
            if (Test-Path -LiteralPath (Join-Path $Dir 'lists\ipset-all.txt')) { $keep += @(Get-Item -LiteralPath (Join-Path $Dir 'lists\ipset-all.txt')) }
        }
        foreach ($f in $keep) {
            $dst = Join-Path $new $f.FullName.Substring($Dir.Length + 1)
            New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null
            Copy-Item -LiteralPath $f.FullName -Destination $dst -Force
        }

        $svc = Get-Service zapret -ErrorAction SilentlyContinue
        $wasRunning = [bool]($svc -and $svc.Status -eq 'Running')
        $current = Get-ZapretCurrent
        Set-Progress "установка $($rel.Version)"
        Stop-ZapretAll -Driver
        if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Recurse -Force }
        $moved = $false
        for ($t = 0; $t -lt 10 -and -not $moved; $t++) {
            try { Rename-Item -LiteralPath $Dir -NewName (Split-Path $old -Leaf); $moved = $true } catch { Start-Sleep -Milliseconds 700 }
        }
        if (-not $moved) {
            if ($wasRunning) { Start-Service zapret -ErrorAction SilentlyContinue }
            Remove-Item -LiteralPath $new -Recurse -Force -ErrorAction SilentlyContinue
            throw "$Dir is in use (open in Explorer or a terminal?) - close it and try again"
        }
        $retune = $false
        try {
            Rename-Item -LiteralPath $new -NewName (Split-Path $Dir -Leaf)
            $use = $current
            if ($current -and -not (Test-Path -LiteralPath (Join-Path $Dir "$current.bat"))) { $use = 'general'; $retune = $true }
            if ($svc) { Install-ZapretService $Dir $use -Force -NoStart:(-not $wasRunning) }
        } catch {
            # put the old version back the way it was
            $err = $_
            Stop-ZapretAll
            if (Test-Path -LiteralPath $Dir) { Remove-Item -LiteralPath $Dir -Recurse -Force -ErrorAction SilentlyContinue }
            Rename-Item -LiteralPath $old -NewName (Split-Path $Dir -Leaf)
            if ($svc -and $current) { Install-ZapretService $Dir $current -Force -NoStart:(-not $wasRunning) }
            throw $err
        }
        Remove-Item -LiteralPath $old -Recurse -Force -ErrorAction SilentlyContinue
        Save-ZState @{ version = (Get-ZapretLocalVersion $Dir); updated = (Get-Now) }
        $note = if ($retune) { " · стратегии $current больше нет" } else { '' }
        Set-Result "zapret обновлён: $local -> $($rel.Version)$note"
        return @{ Updated = $true; Retune = $retune }
    } finally {
        Save-ZState @{ running = $null; progress = $null }
    }
}

# ==================================================================== schedule
# SYSTEM tasks must never run scripts from a user-writable folder (Desktop, user profile):
# mirror only the 3 scripts zapret auto needs into Program Files\Ryoku (admin-writable only).
$SysRoot = Join-Path $env:ProgramFiles 'Ryoku'
function Sync-ZapretSystemCopy {
    $dstScript = Join-Path $SysRoot 'modules\zapret\zapret.ps1'
    if ([string]::Equals($Root.TrimEnd('\'), $SysRoot.TrimEnd('\'), [StringComparison]::OrdinalIgnoreCase)) { return $PSCommandPath }
    New-Item -ItemType Directory -Force (Join-Path $SysRoot 'lib'), (Join-Path $SysRoot 'modules\zapret') | Out-Null
    Copy-Item -LiteralPath (Join-Path $Root 'lib\state.ps1') -Destination (Join-Path $SysRoot 'lib\state.ps1') -Force
    Copy-Item -LiteralPath $PSCommandPath -Destination $dstScript -Force
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'zapret-lib.ps1') -Destination (Join-Path $SysRoot 'modules\zapret\zapret-lib.ps1') -Force
    return $dstScript
}
function Remove-ZapretSystemCopy {
    Remove-Item -LiteralPath (Join-Path $SysRoot 'modules\zapret') -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath (Join-Path $SysRoot 'lib\state.ps1') -Force -ErrorAction SilentlyContinue
    foreach ($d in (Join-Path $SysRoot 'modules'), (Join-Path $SysRoot 'lib'), $SysRoot) {
        if ((Test-Path -LiteralPath $d) -and -not (Get-ChildItem -LiteralPath $d -Force)) { Remove-Item -LiteralPath $d -Force -ErrorAction SilentlyContinue }
    }
}

function Set-ZapretSchedule([bool]$upd, [bool]$strat) {
    if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false }
    if (-not $upd -and -not $strat) {
        Remove-Item -LiteralPath $ScheduleFile -ErrorAction SilentlyContinue
        Remove-ZapretSystemCopy
        Set-Result 'Автоматика zapret выключена'
        return
    }
    $sysScript = Sync-ZapretSystemCopy
    $ps = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $arg = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$sysScript`" auto -Dir `"$Dir`" -State `"$State`""
    if ($upd) { $arg += ' -Update' }
    if ($strat) { $arg += ' -Strategy' }
    $action = New-ScheduledTaskAction -Execute $ps -Argument $arg -WorkingDirectory $SysRoot
    $atLogon = New-ScheduledTaskTrigger -AtLogOn
    $atLogon.Delay = 'PT2M'   # let the network and the VPN come up first
    $daily = New-ScheduledTaskTrigger -Daily -At '13:00'
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -RunOnlyIfNetworkAvailable `
        -ExecutionTimeLimit (New-TimeSpan -Minutes 30) -MultipleInstances IgnoreNew
    $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger @($atLogon, $daily) -Settings $settings -Principal $principal `
        -Description 'Ryoku for Windows: zapret update and strategy check' -Force | Out-Null
    [IO.File]::WriteAllText($ScheduleFile, (@{ update = $upd; strategy = $strat } | ConvertTo-Json), $Utf8NoBom)
    $what = @(); if ($upd) { $what += 'обновление' }; if ($strat) { $what += 'проверка стратегии' }
    Set-Result "Автоматика zapret: $($what -join ' и ') при входе и раз в день"
}

# ======================================================================== main
if ($Command -eq 'status') {
    $st = Read-ZState
    $svc = Get-Service zapret -ErrorAction SilentlyContinue
    Write-Host "dir       $Dir"
    Write-Host "version   $(Get-ZapretLocalVersion $Dir)   latest: $($st.latest) ($($st.checked))"
    Write-Host "service   $(if ($svc) { "$($svc.Status) · $(Get-ZapretCurrent)$(if (Test-ZapretDisabled) { ' · turned off' })" } else { 'none' })"
    Write-Host "schedule  $(if (Test-Path -LiteralPath $ScheduleFile) { Get-Content -LiteralPath $ScheduleFile -Raw } else { 'off' })"
    if ($st.message) { Write-Host "last      $($st.message) ($($st.messageAt))" }
    exit 0
}
if ($Command -eq 'check') {
    try {
        $rel = Get-ZapretLatest
        $local = Get-ZapretLocalVersion $Dir
        if (-not $local) { Set-Result "Последняя версия zapret: $($rel.Version) (не установлен)" $false }
        elseif ((Compare-ZapretVersion $rel.Version $local) -gt 0) { Set-Result "Есть новая версия zapret: $local -> $($rel.Version)" $false }
        else { Set-Result "zapret $local - последняя версия" }
        exit 0
    } catch { Set-Result "Не удалось проверить версию: $($_.Exception.Message)" $false; exit 1 }
}

# the rest changes the service: admin rights (asks UAC, waits, shows the log)
if (-not (Test-Admin)) {
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", $Command, '-Dir', "`"$Dir`"", '-State', "`"$State`"")
    if ($Update) { $a += '-Update' }
    if ($Strategy) { $a += '-Strategy' }
    if ($Force) { $a += '-Force' }
    try { $p = Start-Process powershell.exe -Verb RunAs -Wait -PassThru -WindowStyle Hidden -ArgumentList $a }
    catch { Write-Warn 'admin rights were not granted'; exit 1 }
    if (Test-Path -LiteralPath $LogFile) { Get-Content -LiteralPath $LogFile | Where-Object { $_ -notmatch '^\*{10}|^(Start time|End time|Username|RunAs User|Configuration Name|Machine|Host Application|Process ID|PSVersion|PSEdition|PSCompatibleVersions|BuildVersion|CLRVersion|WSManStackVersion|PSRemotingProtocolVersion|SerializationVersion|Windows PowerShell transcript)' } }
    exit $p.ExitCode
}

$mutex = New-Object System.Threading.Mutex($false, 'Global\RyokuZapret')
if (-not $mutex.WaitOne(0)) { Write-Warn 'zapret.ps1 is already running (update or strategy test)'; exit 2 }
try { Start-Transcript -Path $LogFile -Force | Out-Null } catch { }
$code = 0
try {
    Write-Host "zapret.ps1 $Command  ($Dir, $(Get-Now))"
    # keep the admin-only SYSTEM copy in sync whenever an elevated command runs from the rice folder
    if ($Command -notin 'schedule', 'auto' -and (Test-Path -LiteralPath (Join-Path $SysRoot 'modules\zapret\zapret.ps1'))) {
        try { [void](Sync-ZapretSystemCopy) } catch { }
    }
    switch ($Command) {
        'update' { $u = Invoke-Update; if ($u.Retune) { Invoke-Tune } }   # its strategy is gone from the new release
        'tune' { Invoke-Tune }
        'schedule' { Set-ZapretSchedule ([bool]$Update) ([bool]$Strategy) }
        'on' { Set-ZapretEnabled $true; Set-Result "zapret включён · $(Get-ZapretCurrent)" }
        'off' { Set-ZapretEnabled $false; Set-Result 'zapret выключен · не запустится с Windows, пока не включишь' }
        'auto' {
            if (-not (Test-Path -LiteralPath (Join-Path $Dir 'bin\winws.exe'))) { Write-Skip "zapret is not installed in $Dir"; break }
            $retune = $false
            if ($Update) {
                try { $u = Invoke-Update; $retune = [bool]$u.Retune }
                catch { Set-Result "Обновление zapret не удалось: $($_.Exception.Message)" $false; $code = 1 }
            }
            if ($Strategy) {
                $svc = Get-Service zapret -ErrorAction SilentlyContinue
                if (-not $svc -or $svc.Status -ne 'Running') { Write-Skip 'the zapret service is not running - strategy left alone'; break }
                Start-Sleep -Seconds 3
                Set-Progress 'проверка текущей стратегии'
                $cur = Get-ZapretCurrent
                $r = Invoke-Probe (Get-ZapretTargets)
                Save-ZState @{ progress = $null; live = @{ at = (Get-Now); strategy = $cur; score = $r.Score; max = $r.Max } }
                Write-Host ("  {0}: {1}/{2}  failed: {3}" -f $cur, $r.Score, $r.Max, ($r.Failed -join ' '))
                # what this strategy scored when it was picked: some targets may never open here, that is no reason to retest daily
                $st = Read-ZState
                $expect = $r.Max
                if ($st.tune -and "$($st.tune.best)" -eq $cur -and [int]$st.tune.max -eq $r.Max) { $expect = [int]$st.tune.score }
                if ($retune -or $r.Score -lt $expect) { Invoke-Tune -MustBeat $(if ($retune) { -1 } else { $r.Score }) }
                else { Set-Result "$($cur): $($r.Score)/$($r.Max) - работает как при подборе" }
            }
        }
    }
} catch {
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    Set-Result "Ошибка: $($_.Exception.Message)" $false
    Save-ZState @{ running = $null; progress = $null }
    $code = 1
} finally {
    try { Stop-Transcript | Out-Null } catch { }
    $mutex.ReleaseMutex()
}
exit $code
