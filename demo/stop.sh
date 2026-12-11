#!/usr/bin/env bash
# Stops the demo (Linux, macOS). The data stays: the next start finds it again.
# To delete everything (data, images): see README.md.
set -euo pipefail
cd "$(dirname "$0")"
# any value: only to read compose.yaml
GAME=warhammer GAME_DATA=mock COMPOSE_PROFILES=warhammer,lut docker compose down --remove-orphans
echo "Demo stopped."
