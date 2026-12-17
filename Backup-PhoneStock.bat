@echo off
setlocal
set "SCRIPT=%~dp0backend\scripts\backup.ps1"
if not exist "%SCRIPT%" (
  echo ERROR: The PhoneStock backup script was not found beside this launcher.
  echo Expected: "%SCRIPT%"
  echo Extract the complete PhoneStock folder before running this file.
  pause
  exit /b 2
)
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%"
set "RESULT=%ERRORLEVEL%"
if not "%RESULT%"=="0" echo PhoneStock backup failed with exit code %RESULT%.
pause
exit /b %RESULT%