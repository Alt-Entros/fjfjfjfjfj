' Ryoku for Windows - hand one command to the Ryoku VPN agent (the YASB widget clicks).
' usage: wscript.exe vpn-cmd.vbs window|show|open|ping|exit
' No console window, so no flash. Starts the agent first: its task when there is one (a no-op while it
' runs), otherwise vpn.ps1 agent directly (a second agent just exits).
Set fso = CreateObject("Scripting.FileSystemObject")
Set sh = CreateObject("WScript.Shell")
here = fso.GetParentFolderName(WScript.ScriptFullName)                      ' modules\vpn
root = fso.GetParentFolderName(fso.GetParentFolderName(here))              ' the rice
' this PC's state folder, the same rule as lib\state.ps1: %RYOKU_STATE%, else %LOCALAPPDATA%\Ryoku
state = sh.ExpandEnvironmentStrings("%RYOKU_STATE%")
If state = "%RYOKU_STATE%" Or state = "" Then state = sh.ExpandEnvironmentStrings("%LOCALAPPDATA%") & "\Ryoku"
If Not fso.FolderExists(state) Then fso.CreateFolder state
dir = state & "\vpn"
If Not fso.FolderExists(dir) Then fso.CreateFolder dir
If WScript.Arguments.Count > 0 Then
    Set f = fso.CreateTextFile(dir & "\cmd", True)
    f.Write WScript.Arguments(0)
    f.Close
End If
If sh.Run("schtasks.exe /run /tn ""Ryoku VPN""", 0, True) <> 0 Then
    sh.Run "wscript.exe """ & root & "\lib\run-hidden.vbs"" """ & here & "\vpn.ps1"" agent", 0, False
End If
