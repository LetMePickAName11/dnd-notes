@echo off
rem Backs up, downloads the newest version and restarts
rem Runs start.ps1 without PowerShell's "running scripts is disabled on this system" check.
setlocal EnableDelayedExpansion
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0start.ps1" update %*
set "CODE=!ERRORLEVEL!"
rem Opened by double-clicking: keep the window open to read what happened
echo !cmdcmdline! | findstr /i /c:"%~nx0" >nul && pause
exit /b %CODE%
