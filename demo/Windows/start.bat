@echo off
rem Windows: double-click to start the demo (it asks which game and which data)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\scripts\start.ps1" %*
pause
