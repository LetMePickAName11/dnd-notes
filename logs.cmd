@echo off
rem Follows the app's log. Ctrl+C stops following; the app keeps running
rem Runs start.ps1 without PowerShell's "running scripts is disabled on this system" check.
rem All in one block: Windows reads a .cmd file as it goes, and update may replace this file while it runs.
setlocal EnableDelayedExpansion
(
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0start.ps1" logs %*
  set "CODE=!ERRORLEVEL!"
  exit /b !CODE!
)
