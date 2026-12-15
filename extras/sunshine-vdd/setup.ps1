#Requires -RunAsAdministrator
# One-time setup: Virtual Display Driver + ViGEmBus (DS4) + Sunshine config that turns the
# virtual display on only while a Moonlight session is running.
$ErrorActionPreference = 'Stop'

$Src        = $PSScriptRoot
$Pkg        = 'C:\Users\alt\AppData\Local\Microsoft\WinGet\Packages\VirtualDrivers.Virtual-Display-Driver_Microsoft.Winget.Source_8wekyb3d8bbwe'
$DriverDir  = Join-Path $Pkg 'SignedDrivers\x86\VDD'          # "x86" in this package is the x64 build
$Devcon     = Join-Path $Pkg 'Dependencies\devcon.exe'
$VddCfgDir  = 'C:\VirtualDisplayDriver'                         # the driver reads vdd_settings.xml from here
$ScriptsDir = 'C:\Program Files\VDD-Sunshine'                   # admin-only, because Sunshine runs these elevated
$SunCfgDir  = 'C:\Program Files\Sunshine\config'
$SunConf    = Join-Path $SunCfgDir 'sunshine.conf'
$SunLog     = Join-Path $SunCfgDir 'sunshine.log'
$Winget     = 'C:\Users\alt\AppData\Local\Microsoft\WindowsApps\winget.exe'

New-Item -ItemType Directory -Force "$env:ProgramData\VDD-Sunshine" | Out-Null
Start-Transcript -Path "$env:ProgramData\VDD-Sunshine\setup.log" -Force | Out-Null

function Step([string]$m) { Write-Host "`n=== $m" -ForegroundColor Cyan }

try {
    Step 'Copying scripts and VDD settings'
    New-Item -ItemType Directory -Force $ScriptsDir, $VddCfgDir | Out-Null
    Copy-Item "$Src\vdd-common.ps1", "$Src\vdd-on.ps1", "$Src\vdd-off.ps1" $ScriptsDir -Force
    Copy-Item "$Src\vdd_settings.xml" (Join-Path $VddCfgDir 'vdd_settings.xml') -Force
    New-Item -Path 'HKLM:\SOFTWARE\MikeTheTech\VirtualDisplayDriver' -Force | Out-Null
    Set-ItemProperty 'HKLM:\SOFTWARE\MikeTheTech\VirtualDisplayDriver' -Name VDDPATH -Value $VddCfgDir
    . (Join-Path $ScriptsDir 'vdd-common.ps1')

    Step 'Installing Virtual Display Driver'
    if (Get-VddPnpDevice) {
        Write-Host 'Already installed.'
    } else {
        $sig = Get-AuthenticodeSignature (Join-Path $DriverDir 'mttvdd.cat')
        if ($sig.Status -ne 'Valid') { throw "Driver catalog signature is $($sig.Status)" }
        & pnputil.exe /add-driver (Join-Path $DriverDir 'MttVDD.inf') /install | Out-Host
        & $Devcon install (Join-Path $DriverDir 'MttVDD.inf') 'Root\MttVDD' | Out-Host
        for ($i = 0; $i -lt 30 -and -not (Get-VddPnpDevice); $i++) { Start-Sleep 1 }
        if (-not (Get-VddPnpDevice)) { throw 'VDD device did not appear after install' }
    }

    Step 'Installing ViGEmBus (DualShock 4 emulation)'
    $vigem = Get-PnpDevice -ErrorAction SilentlyContinue | Where-Object { $_.FriendlyName -match 'Virtual Gamepad Emulation Bus' }
    if ($vigem) { Write-Host 'Already installed.' }
    else {
        & $Winget install --id ViGEm.ViGEmBus -e --silent --accept-source-agreements --accept-package-agreements | Out-Host
    }

    Step 'Turning the virtual display on once to read its Sunshine display id'
    $vddName = Enable-Vdd $Script:DefaultWidth $Script:DefaultHeight 60
    Write-Host "Virtual display is $vddName"

    $sinceRestart = Get-Date
    Restart-Service SunshineService -Force
    $deviceId = $null
    for ($i = 0; $i -lt 40 -and -not $deviceId; $i++) {
        Start-Sleep 1
        if (-not (Test-Path $SunLog) -or (Get-Item $SunLog).LastWriteTime -lt $sinceRestart) { continue }
        $text = Get-Content $SunLog -Raw
        $idx = $text.LastIndexOf('Currently available display devices:')
        if ($idx -lt 0) { continue }
        $m = [regex]::Match($text.Substring($idx), '(?s)\[\r?\n.*?\r?\n\]')
        if (-not $m.Success) { continue }
        $devices = $m.Value | ConvertFrom-Json
        $vdd = $devices | Where-Object { $_.display_name -eq $vddName } | Select-Object -First 1
        if ($vdd) { $deviceId = $vdd.device_id }
    }
    if (-not $deviceId) { throw "Could not find $vddName in Sunshine's display list ($SunLog)" }
    Write-Host "Sunshine display id: $deviceId"

    Step 'Writing sunshine.conf'
    if ((Test-Path $SunConf) -and (Get-Item $SunConf).Length -gt 0) {
        Copy-Item $SunConf "$SunConf.bak-$(Get-Date -Format yyyyMMdd-HHmmss)"
    }
    $ps  = 'powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File'
    $do  = "$ps \`"C:/Program Files/VDD-Sunshine/vdd-on.ps1\`""
    $un  = "$ps \`"C:/Program Files/VDD-Sunshine/vdd-off.ps1\`""
    $conf = @"
# Capture: virtual display on the RTX 3050, encoded with NVENC
output_name = $deviceId
encoder = nvenc
# Sunshine's own display switching is off: the prep commands below handle the virtual display
dd_configuration_option = disabled
global_prep_cmd = [{"do":"$do","undo":"$un","elevated":true}]

# Gamepad: emulate a DualShock 4 through ViGEmBus (touchpad, motion, lightbar)
controller = enabled
gamepad_driver = vigembus
gamepad = ds4
motion_as_ds4 = enabled
touchpad_as_ds4 = enabled
ds4_back_as_touchpad_click = enabled
"@
    Set-Content -Path $SunConf -Value $conf -Encoding ascii
    Get-Content $SunConf | Out-Host

    Step 'Turning the virtual display off and restarting Sunshine'
    Disable-Vdd
    Restart-Service SunshineService -Force
    Start-Sleep 3
    Get-Service SunshineService | Format-Table Name, Status | Out-Host

    Write-Host "`nDone. Log: $env:ProgramData\VDD-Sunshine\setup.log" -ForegroundColor Green
}
catch {
    Write-Host "`nFAILED: $_" -ForegroundColor Red
    Write-Host $_.ScriptStackTrace
}
finally {
    Stop-Transcript | Out-Null
}
