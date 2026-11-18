@echo off
rem Asks again who will use the server (only this computer, home network or online) and saves it in .env
rem Runs start.ps1 without PowerShell's "running scripts is disabled on this system" check.
rem All in one block: Windows reads a .cmd file as it goes, and update may replace this file while it runs.
setlocal EnableDelayedExpansion
(
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0start.ps1" setup %*
  set "CODE=!ERRORLEVEL!"
  rem Opened by double-clicking, so its name is in the command line: keep the window open to read the result.
  rem No pipe here, since delayed expansion doesn't work inside one.
  set "CMDLINE=!cmdcmdline!"
  set "CMDLINE=!CMDLINE:"=!"
  if /i not "!CMDLINE:%~nx0=!"=="!CMDLINE!" pause
  exit /b !CODE!
)
