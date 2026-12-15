# Sunshine global "undo" command: turn the virtual display off when the session ends.
. (Join-Path $PSScriptRoot 'vdd-common.ps1')
try {
    Write-VddLog 'Stream end'
    Disable-Vdd
    exit 0
} catch {
    Write-VddLog "ERROR: $_"
    exit 1
}
