#!/usr/bin/env bash
# Stops the demo (Linux, macOS), through the launchers linux/stop.sh and macos/stop.command.
# The data stays: the next start finds it again. To delete everything: see README.md.
set -euo pipefail
# the demo folder, where compose.yaml is
cd "$(dirname "$0")/.."
# any value: only to read compose.yaml
GAME=warhammer GAME_DATA=mock COMPOSE_PROFILES=warhammer,lut docker compose down --remove-orphans
echo "Demo stopped."
