@echo off
setlocal
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Update-PbzFrameGuard.ps1" %*
set "PatchResult=%errorlevel%"
pause
exit /b %PatchResult%
