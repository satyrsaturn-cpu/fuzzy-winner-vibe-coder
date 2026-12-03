@echo off
setlocal
if /I "%~1"=="-StartupTest" goto startup_test
start "" "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0joke-widget.ps1"
exit /b %errorlevel%

:startup_test
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0joke-widget.ps1" -StartupTest
exit /b %errorlevel%
