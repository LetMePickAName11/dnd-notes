@echo off
rem Follows the app's log. Ctrl+C stops following; the app keeps running
rem Runs start.ps1 without PowerShell's "running scripts is disabled on this system" check.
setlocal EnableDelayedExpansion
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0start.ps1" logs %*
set "CODE=!ERRORLEVEL!"
exit /b %CODE%
