@echo off
setlocal
chcp 65001 >nul

net session >nul 2>&1
if "%errorlevel%"=="0" goto elevated

echo Requesting administrator permission...
powershell.exe -NoLogo -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
exit /b %errorlevel%

:elevated
set "SCRIPT_DIR=%~dp0"
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%Setup-Interactive.ps1"
set "EXIT_CODE=%ERRORLEVEL%"
echo.
if not "%EXIT_CODE%"=="0" echo Installation did not complete. Exit code: %EXIT_CODE%.
pause
exit /b %EXIT_CODE%
