@echo off
setlocal
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
if "%~1"=="" goto menu
"%PS%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0tecnofix.ps1" %*
goto done
:menu
"%PS%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0tecnofix-menu.ps1"
:done
set "RC=%ERRORLEVEL%"
echo.
echo TECNOFIX codigo de salida: %RC%
if "%~1"=="" if not "%RC%"=="0" pause
exit /b %RC%
