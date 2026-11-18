@echo off
rem Maintenance commands, e.g. .\admin.cmd reset-link <username>. See .\admin.cmd help
rem Runs start.ps1 without PowerShell's "running scripts is disabled on this system" check.
setlocal EnableDelayedExpansion
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0start.ps1" admin %*
set "CODE=!ERRORLEVEL!"
exit /b %CODE%
