@echo off
rem Windows: double-click to stop the demo. The data stays: the next start finds it again.
cd /d "%~dp0"
set GAME=warhammer
set GAME_DATA=mock
set COMPOSE_PROFILES=warhammer,lut
docker compose down --remove-orphans
echo Demo stopped.
pause
