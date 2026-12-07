@echo off
rem MdViewer uninstall. Double-click this file.
rem All messages are shown by setup.ps1 (Japanese). This file is ASCII only on purpose.
setlocal
cd /d "%TEMP%"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup.ps1" -Uninstall %*
if %ERRORLEVEL% EQU 1 goto failed
exit /b %ERRORLEVEL%

:failed
echo.
echo [ERROR] setup.ps1 could not be started.
echo Please take a screenshot of this window and contact where you obtained MdViewer.
echo.
pause
exit /b 1
