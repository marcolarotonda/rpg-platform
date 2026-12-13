#!/usr/bin/env bash
# Linux: starts the demo over from scratch (it asks what to delete). In a terminal:
#   ./reset.sh [mock|real|all] [--yes]
exec "$(dirname "$0")/../scripts/reset.sh" "$@"
