@echo off
setlocal
set "SCRIPT=%~dp0backend\scripts\install.ps1"
if not exist "%SCRIPT%" (
  echo ERROR: The PhoneStock installer was not found beside this launcher.
  echo Expected: "%SCRIPT%"
  echo Extract the complete PhoneStock folder before running this file.
  pause
  exit /b 2
)
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%"
set "RESULT=%ERRORLEVEL%"
if not "%RESULT%"=="0" echo PhoneStock installation failed with exit code %RESULT%.
pause
exit /b %RESULT%