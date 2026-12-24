#!/usr/bin/env bash
# Linux: stops the demo. The next start begins from scratch.
exec "$(dirname "$0")/../scripts/stop.sh" "$@"
