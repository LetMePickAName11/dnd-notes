@echo off
rem Asks again who will use the server (only this computer, home network or online) and saves it in .env
rem Runs start.ps1 without PowerShell's "running scripts is disabled on this system" check.
setlocal EnableDelayedExpansion
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0start.ps1" setup %*
set "CODE=!ERRORLEVEL!"
rem Opened by double-clicking: keep the window open to read what happened
echo !cmdcmdline! | findstr /i /c:"%~nx0" >nul && pause
exit /b %CODE%
