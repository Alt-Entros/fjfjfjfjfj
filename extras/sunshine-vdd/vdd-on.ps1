# Sunshine global "do" command: turn the virtual display on at the client's resolution/FPS.
. (Join-Path $PSScriptRoot 'vdd-common.ps1')
try {
    $w = [int]("0$env:SUNSHINE_CLIENT_WIDTH");  if ($w -le 0) { $w = $Script:DefaultWidth }
    $h = [int]("0$env:SUNSHINE_CLIENT_HEIGHT"); if ($h -le 0) { $h = $Script:DefaultHeight }
    $f = [int]("0$env:SUNSHINE_CLIENT_FPS");    if ($f -le 0) { $f = $Script:DefaultFps }
    Write-VddLog "Stream start from client '$env:SUNSHINE_CLIENT_NAME' requesting ${w}x${h}@${f}"
    Enable-Vdd $w $h $f | Out-Null
    exit 0
} catch {
    Write-VddLog "ERROR: $_"
    exit 1
}
