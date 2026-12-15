' Ryoku for Windows - start a PowerShell script with no window at all (not even a flash).
' usage: wscript.exe run-hidden.vbs "C:\path\script.ps1" [args...]
' Waits for the script and returns its exit code, so Task Scheduler can restart it on failure.
Set sh = CreateObject("WScript.Shell")
cmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File """ & WScript.Arguments(0) & """"
For i = 1 To WScript.Arguments.Count - 1
    cmd = cmd & " " & WScript.Arguments(i)
Next
WScript.Quit sh.Run(cmd, 0, True)
