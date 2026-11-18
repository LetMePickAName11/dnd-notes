@echo off
rem Stops everything. Your data stays; start again with start.cmd
rem Runs start.ps1 without PowerShell's "running scripts is disabled on this system" check.
setlocal EnableDelayedExpansion
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0start.ps1" stop %*
set "CODE=!ERRORLEVEL!"
rem Opened by double-clicking: keep the window open to read what happened
echo !cmdcmdline! | findstr /i /c:"%~nx0" >nul && pause
exit /b %CODE%
