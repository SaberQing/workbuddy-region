@echo off
chcp 65001 >nul 2>nul
setlocal
cd /d "%~dp0"

where pwsh >nul 2>nul
if errorlevel 1 goto useps5
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0menu.ps1"
goto end

:useps5
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0menu.ps1"

:end
set RC=%errorlevel%
if not "%RC%"=="0" (
  echo.
  echo [menu exited with code %RC%]
  pause
)
endlocal
