#!/usr/bin/env bash
# macOS: double-click to start the demo (it asks which game and which data)
cd "$(dirname "$0")"
./start.sh
read -r -p "Press Enter to close this window"
