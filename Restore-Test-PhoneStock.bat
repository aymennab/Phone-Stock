@echo off
setlocal
if "%~1"=="" (
  echo Usage: Restore-Test-PhoneStock.bat path\to\phonestock-backup.zip
  echo This test restores only into a disposable PostgreSQL container.
  pause
  exit /b 2
)
set "SCRIPT=%~dp0backend\scripts\restore-test.ps1"
if not exist "%SCRIPT%" (
  echo ERROR: The PhoneStock restore-test script was not found.
  echo Expected: "%SCRIPT%"
  echo Extract the complete PhoneStock-Windows-Server.zip before running this launcher.
  pause
  exit /b 2
)
if not exist "%~f1" (
  echo ERROR: Backup archive not found: "%~f1"
  pause
  exit /b 2
)
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" -Archive "%~f1"
set "RESULT=%ERRORLEVEL%"
if not "%RESULT%"=="0" echo Restore test failed. The live database was not targeted.
pause
exit /b %RESULT%
