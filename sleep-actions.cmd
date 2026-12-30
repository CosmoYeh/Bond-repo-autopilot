@echo off
setlocal
set "SCRIPT_DIR=%~dp0"
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%RepoAuto.ps1" -Action SleepActions -ConfigPath "%SCRIPT_DIR%config.json"
set "EXIT_CODE=%ERRORLEVEL%"
echo.
if not "%EXIT_CODE%"=="0" echo Sleep-action configuration failed with exit code %EXIT_CODE%.
pause
exit /b %EXIT_CODE%
