# Ryoku for Windows - zapret (Flowseal/zapret-discord-youtube) helpers, dot-sourced by install.ps1 and modules\zapret\zapret.ps1.
# The service is what service.bat "Install Service" makes, built here without its interactive menu.

$ZapretSvcKey = 'HKLM:\SYSTEM\CurrentControlSet\Services\zapret'
$ZapretRepo = 'Flowseal/zapret-discord-youtube'

if (-not (Get-Command Write-Ok -ErrorAction SilentlyContinue)) {
    function Write-Ok([string]$t) { Write-Host "  +  $t" -ForegroundColor Green }
    function Write-Skip([string]$t) { Write-Host "  =  $t" -ForegroundColor DarkGray }
    function Write-Warn([string]$t) { Write-Host "  !  $t" -ForegroundColor Yellow }
}

function Get-ZapretCurrent {
    return "$((Get-ItemProperty -LiteralPath $ZapretSvcKey -Name 'zapret-discord-youtube' -ErrorAction SilentlyContinue).'zapret-discord-youtube')"
}

# where the service points to, else the default folder
# turned off in Ryoku Settings: the service exists but its start type is Disabled (Start = 4).
# Read from the registry - a normal user may not query the service config itself.
function Test-ZapretDisabled {
    return (Get-ItemProperty -LiteralPath $ZapretSvcKey -Name 'Start' -ErrorAction SilentlyContinue).Start -eq 4
}

function Get-ZapretDir([string]$fallback = 'C:\zapret') {
    $img = "$((Get-ItemProperty -LiteralPath $ZapretSvcKey -Name 'ImagePath' -ErrorAction SilentlyContinue).ImagePath)"
    if ($img -match '^"?([^"]+)\\bin\\winws\.exe') { return $Matches[1] }
    return $fallback
}

# strategy files in natural order: general, general (ALT), general (ALT2) ... general (ALT10)
function Get-ZapretStrategies([string]$dir) {
    if (-not (Test-Path -LiteralPath $dir)) { return @() }
    return @(Get-ChildItem -LiteralPath $dir -Filter 'general*.bat' |
        Sort-Object { [regex]::Replace($_.BaseName, '\d+', { param($m) $m.Value.PadLeft(8, '0') }) } | ForEach-Object { $_.BaseName })
}

# service.bat: set "LOCAL_VERSION=1.10.4"
function Get-ZapretLocalVersion([string]$dir) {
    $f = Join-Path $dir 'service.bat'
    if (-not (Test-Path -LiteralPath $f)) { return '' }
    foreach ($l in Get-Content -LiteralPath $f -TotalCount 40) {
        if ($l -match 'LOCAL_VERSION=([^"\s]+)') { return $Matches[1] }
    }
    return ''
}

# -1 / 0 / 1 like a version compare; non-numeric tags fall back to "different = newer"
function Compare-ZapretVersion([string]$a, [string]$b) {
    $va = $null; $vb = $null
    if ([version]::TryParse(($a -replace '^v', ''), [ref]$va) -and [version]::TryParse(($b -replace '^v', ''), [ref]$vb)) { return $va.CompareTo($vb) }
    if ($a -eq $b) { return 0 }
    return 1
}

function Get-ZapretGameFilter([string]$dir) {
    $r = @{ TCP = '12'; UDP = '12' }   # service.bat's "disabled" value
    $flag = Join-Path $dir 'utils\game_filter.enabled'
    if (-not (Test-Path -LiteralPath $flag)) { return $r }
    $mode = 'disabled'; $tcp = '1024-65535'; $udp = '1024-65535'
    foreach ($l in Get-Content -LiteralPath $flag) {
        $k, $v = $l -split '=', 2
        switch ($k.Trim().ToLower()) {
            'mode' { $mode = "$v".Trim() }
            'all'  { $mode = 'all' }
            'tcp'  { if ("$v".Trim() -match '^\d+(-\d+)?(,\d+(-\d+)?)*$') { $tcp = $v.Trim() } elseif (-not $v) { $mode = 'tcp' } }
            'udp'  { if ("$v".Trim() -match '^\d+(-\d+)?(,\d+(-\d+)?)*$') { $udp = $v.Trim() } elseif (-not $v) { $mode = 'udp' } }
        }
    }
    if ($mode -in 'all', 'tcp') { $r.TCP = $tcp }
    if ($mode -in 'all', 'udp') { $r.UDP = $udp }
    return $r
}

# user lists referenced by every strategy (service.bat :load_user_lists)
function Initialize-ZapretUserLists([string]$dir) {
    $lists = Join-Path $dir 'lists'
    $defaults = @{
        'ipset-exclude-user.txt' = "203.0.113.113/32`r`n"
        'list-general-user.txt'  = "# Never leave this file empty`r`ndomain.example.abc`r`n"
        'list-exclude-user.txt'  = "domain.example.abc`r`n"
    }
    foreach ($n in $defaults.Keys) {
        $f = Join-Path $lists $n
        if (-not (Test-Path -LiteralPath $f)) { [IO.File]::WriteAllText($f, $defaults[$n], [Text.Encoding]::ASCII) }
    }
}

# winws arguments of a strategy: the line with winws.exe plus its ^-continued lines, variables filled in
function Get-ZapretWinwsArgs([string]$dir, [string]$strategy) {
    $bat = Join-Path $dir "$strategy.bat"
    if (-not (Test-Path -LiteralPath $bat)) {
        throw "zapret strategy '$strategy' not found. Available: $((Get-ZapretStrategies $dir) -join ', ')"
    }
    $lines = Get-Content -LiteralPath $bat
    $i = 0; while ($i -lt $lines.Count -and $lines[$i] -notmatch 'winws\.exe') { $i++ }
    if ($i -ge $lines.Count) { throw "no winws.exe call in $bat" }
    $parts = New-Object System.Collections.Generic.List[string]
    for (; $i -lt $lines.Count; $i++) {
        $l = $lines[$i].Trim()
        $more = $l.EndsWith('^')
        $parts.Add($l.TrimEnd('^').Trim())
        if (-not $more) { break }
    }
    $cmd = $parts -join ' '
    $at = $cmd.IndexOf('winws.exe"')
    if ($at -lt 0) { throw "unexpected winws.exe call in $bat" }
    $lists = Join-Path $dir 'lists'
    $gf = Get-ZapretGameFilter $dir
    $a = $cmd.Substring($at + 10).Trim()
    $a = $a.Replace('%BIN%', (Join-Path $dir 'bin') + '\').Replace('%LISTS%', $lists + '\')
    $a = $a.Replace('%GameFilterTCP%', $gf.TCP).Replace('%GameFilterUDP%', $gf.UDP).Replace('%GameFilter%', $gf.TCP)
    $a = $a.Replace('^!', '!')   # cmd escape: ^! is a literal ! (winws: "default fake")
    if ($a -match '%\w+%') { throw "unsupported variable $($Matches[0]) in $bat" }
    return $a
}

function Remove-ZapretService {
    if (-not (Get-Service zapret -ErrorAction SilentlyContinue)) { return }
    Stop-Service zapret -Force -ErrorAction SilentlyContinue
    & sc.exe delete zapret | Out-Null
    for ($t = 0; $t -lt 20 -and (Get-Service zapret -ErrorAction SilentlyContinue); $t++) { Start-Sleep -Milliseconds 500 }
}

# every winws, the service's and any started by hand from a .bat
function Stop-ZapretAll([switch]$Driver) {
    Stop-Service zapret -Force -ErrorAction SilentlyContinue
    Get-Process winws -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    for ($t = 0; $t -lt 20 -and (Get-Process winws -ErrorAction SilentlyContinue); $t++) { Start-Sleep -Milliseconds 250 }
    if ($Driver) {   # unloads WinDivert64.sys so its file can be replaced (service.bat :service_remove)
        foreach ($d in 'WinDivert', 'WinDivert14') { & sc.exe stop $d 2>$null | Out-Null }
        Start-Sleep -Milliseconds 500
    }
}

# -Force recreates it even when it already runs this strategy (after an update the .bat may differ)
# A service the user turned off (Set-ZapretEnabled $false) stays off: recreated as Disabled and not started.
function Install-ZapretService([string]$dir, [string]$strategy, [switch]$Force, [switch]$NoStart) {
    $svc = Get-Service zapret -ErrorAction SilentlyContinue
    $off = $svc -and (Test-ZapretDisabled)
    if ($off) { $NoStart = $true }
    if (-not $Force -and $svc -and (Get-ZapretCurrent) -eq $strategy) {
        if ($off) { Write-Skip "zapret is turned off (Ryoku Settings -> zapret) - strategy '$strategy', left off"; return }
        if ($svc.Status -ne 'Running' -and -not $NoStart) { Start-Service zapret }
        Write-Skip "zapret service already runs '$strategy'"; return
    }
    Initialize-ZapretUserLists $dir
    $winwsArgs = Get-ZapretWinwsArgs $dir $strategy
    Remove-ZapretService
    # service.bat :tcp_enable
    & netsh.exe interface tcp set global timestamps=enabled | Out-Null
    $winws = Join-Path $dir 'bin\winws.exe'
    New-Service -Name zapret -DisplayName 'zapret' -Description 'Zapret DPI bypass software' -StartupType $(if ($off) { 'Disabled' } else { 'Automatic' }) `
        -BinaryPathName "`"$winws`" $winwsArgs" | Out-Null
    Set-ItemProperty -LiteralPath $ZapretSvcKey -Name 'zapret-discord-youtube' -Value $strategy
    if (-not $NoStart) { Start-Service zapret }
    if ($off) { Write-Ok "zapret service: '$strategy' (turned off - stays off until you turn it on)" }
    else { Write-Ok "zapret service: '$strategy' (starts with Windows)" }
}

# the on/off switch: on = starts with Windows and runs now; off = stopped and does not start with Windows (admin)
function Set-ZapretEnabled([bool]$on) {
    if (-not (Get-Service zapret -ErrorAction SilentlyContinue)) { throw 'zapret service is not installed' }
    if ($on) {
        Set-Service zapret -StartupType Automatic
        Start-Service zapret
    } else {
        Stop-ZapretAll   # the service and any winws started by hand from a .bat
        Set-Service zapret -StartupType Disabled
    }
}

function Test-ZapretFiles([string]$dir) {
    foreach ($f in 'bin\winws.exe', 'bin\WinDivert64.sys', 'bin\WinDivert.dll') {
        if (-not (Test-Path -LiteralPath (Join-Path $dir $f))) {
            throw "$f is missing - the antivirus probably quarantined WinDivert. Add $dir to its exclusions yourself, then try again."
        }
    }
}
