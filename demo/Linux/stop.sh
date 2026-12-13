#!/usr/bin/env bash
# Linux: stops the demo. The data stays: the next start finds it again.
exec "$(dirname "$0")/../scripts/stop.sh" "$@"
