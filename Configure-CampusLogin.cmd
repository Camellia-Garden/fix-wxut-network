@echo off
powershell.exe -NoLogo -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0CampusLogin.ps1" -Configure
exit /b %errorlevel%
