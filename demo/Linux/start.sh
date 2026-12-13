#!/usr/bin/env bash
# Linux: starts the demo (it asks which game and which data). In a terminal, from anywhere:
#   ./start.sh [warhammer|lut] [--real]
exec "$(dirname "$0")/../scripts/start.sh" "$@"
