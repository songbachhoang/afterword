@echo off
rem Installs Afterword on a Kobo plugged into this PC. Double-click this file.
rem It runs install-afterword.ps1 (next to this file), which does the work and explains each step.
if not exist "%~dp0install-afterword.ps1" goto unzip
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install-afterword.ps1"
echo.
pause
exit /b
:unzip
echo Unzip the whole Afterword-for-Kobo.zip first (right-click it, then Extract All),
echo then double-click "Install Afterword.bat" in the unzipped folder.
echo.
pause
