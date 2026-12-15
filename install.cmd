@echo off
rem Ryoku for Windows - double-click installer (runs install.ps1 without changing the system execution policy first)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
echo.
pause
