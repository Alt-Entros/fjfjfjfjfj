# Ryoku for Windows - background helpers as Task Scheduler tasks (dot-sourced).
# Why tasks and not the Run key: a task is started by the Task Scheduler service, so it does not
# die with whatever process launched it, it runs with no window (via run-hidden.vbs), and it is
# restarted automatically if it ever crashes.

# -Highest: runs elevated without a UAC prompt at logon (registering it needs admin once)
function Register-RyokuTask([string]$Name, [string]$Script, [string]$Arguments = '', [switch]$Highest) {
    $vbs = Join-Path $PSScriptRoot 'run-hidden.vbs'
    $arg = '"{0}" "{1}" {2}' -f $vbs, $Script, $Arguments
    $action = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument $arg.Trim() -WorkingDirectory (Split-Path $Script)
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
        -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 99 -RestartInterval (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew
    $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel $(if ($Highest) { 'Highest' } else { 'Limited' })
    Register-ScheduledTask -TaskName $Name -Action $action -Trigger $trigger -Settings $settings -Principal $principal `
        -Description 'Ryoku for Windows background helper' -Force | Out-Null
}

function Start-RyokuTask([string]$Name) { Start-ScheduledTask -TaskName $Name }

function Unregister-RyokuTask([string]$Name, [string]$ScriptPattern) {
    $t = Get-ScheduledTask -TaskName $Name -ErrorAction SilentlyContinue
    if ($t) { Stop-ScheduledTask -TaskName $Name -ErrorAction SilentlyContinue; Unregister-ScheduledTask -TaskName $Name -Confirm:$false }
    Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" |
        Where-Object { $_.CommandLine -like $ScriptPattern -and $_.ProcessId -ne $PID } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
}

# Ryoku Agent (RyokuAgent.exe: double space -> ". ", quiet taskbar): task "Ryoku Agent" at logon, no admin rights.
# Its features are switched in settings.json (Ryoku Settings), the agent re-reads it by itself.
function Start-RyokuAgent {
    $exe = Join-Path (Split-Path $PSScriptRoot) 'RyokuAgent.exe'
    if (-not (Test-Path -LiteralPath $exe)) { Write-Host "  !  $exe not found (build.ps1 builds it)" -ForegroundColor Yellow; return }
    $action = New-ScheduledTaskAction -Execute $exe -WorkingDirectory (Split-Path $exe)
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
        -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 99 -RestartInterval (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew
    $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
    $t = Get-ScheduledTask -TaskName 'Ryoku Agent' -ErrorAction SilentlyContinue
    if (-not $t -or $t.Actions[0].Execute -ne $exe) {
        Register-ScheduledTask -TaskName 'Ryoku Agent' -Action $action -Trigger $trigger -Settings $settings -Principal $principal `
            -Description 'Ryoku for Windows: double space -> period, quiet taskbar' -Force | Out-Null
    }
    if (-not (Get-Process RyokuAgent -ErrorAction SilentlyContinue)) { Start-ScheduledTask -TaskName 'Ryoku Agent' }
    Write-Host '  +  Ryoku Agent: double space -> period, quiet taskbar (task "Ryoku Agent", at logon)' -ForegroundColor Green
}

# asks the agent to quit (it puts the taskbar back first); -Unregister also removes the task
function Stop-RyokuAgent([switch]$Unregister) {
    try { $e = [System.Threading.EventWaitHandle]::OpenExisting('Local\RyokuAgentQuit'); [void]$e.Set(); $e.Dispose() } catch { }
    for ($i = 0; $i -lt 30 -and (Get-Process RyokuAgent -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Milliseconds 100 }
    Get-Process RyokuAgent -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    if ($Unregister) { Unregister-ScheduledTask -TaskName 'Ryoku Agent' -Confirm:$false -ErrorAction SilentlyContinue }
}

# old style entries (Run key) from earlier versions
function Remove-RyokuRunEntry([string]$Name) {
    Remove-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name $Name -ErrorAction SilentlyContinue
}
