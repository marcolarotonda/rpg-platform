@echo off
rem Windows: double-click to start the demo over from scratch (it asks what to delete)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\scripts\reset.ps1" %*
pause
