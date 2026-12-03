@echo off
setlocal
set "widget=%~dpn0.ps1"
set "ps=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if "%MFI_WEATHER_WIDGET_TEST%"=="1" (
    "%ps%" -NoProfile -STA -ExecutionPolicy Bypass -File "%widget%"
    exit /b
)
start "" "%ps%" -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "%widget%"