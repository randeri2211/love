@echo off
rem Double-click to build the game for testers(see build.ps1), the window stays open to show how it went
rem and the builds folder opens when it worked
chcp 65001 >nul
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build.ps1"
if errorlevel 1 (
    echo.
    echo The build failed, see the error above.
) else (
    start "" explorer "%~dp0..\..\builds"
)
echo.
pause
