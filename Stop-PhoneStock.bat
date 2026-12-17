@echo off
setlocal
set "SCRIPT=%~dp0backend\scripts\stop.ps1"
if not exist "%SCRIPT%" (
  echo ERROR: The PhoneStock server files were not found beside this launcher.
  echo Expected: "%SCRIPT%"
  echo Extract the complete PhoneStock-Windows-Server.zip and run this file from its PhoneStock-Server folder.
  pause
  exit /b 2
)
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%"
set "RESULT=%ERRORLEVEL%"
if not "%RESULT%"=="0" (
  echo PhoneStock stop command failed with exit code %RESULT%.
  pause
)
exit /b %RESULT%
