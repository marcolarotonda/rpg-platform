#!/usr/bin/env bash
# Clone the projects listed in repos.txt into ../projects/, or update the ones already
# cloned. Safe to run again. Then start everything with Docker (see compose.yaml).
#
# Usage: ./setup.sh [--no-pull]
#   --no-pull   don't update projects that are already cloned
set -euo pipefail
DEV=$(cd "$(dirname "$0")" && pwd)
PROJECTS="$(dirname "$DEV")/projects"

PULL=true
case "${1:-}" in
    "") ;;
    --no-pull) PULL=false ;;
    *) echo "usage: $0 [--no-pull]"; exit 1 ;;
esac

command -v git >/dev/null || { echo "git not found"; exit 1; }
mkdir -p "$PROJECTS"
cd "$PROJECTS"

while read -r dir url; do
    [[ -z "$dir" || "$dir" == \#* ]] && continue
    if [ ! -d "$dir/.git" ]; then
        echo "$dir: cloning"
        git clone --quiet "$url" "$dir"
    elif ! $PULL; then
        echo "$dir: present"
    elif [ -n "$(git -C "$dir" status --porcelain)" ]; then
        echo "$dir: local changes, not updated"
    else
        echo "$dir: updating"
        git -C "$dir" pull --quiet --ff-only || echo "$dir: pull failed, left as is"
    fi
done <"$DEV/repos.txt"

echo
echo "Start a game with: ./start.sh warhammer   (or lut; --real for the real game data)"
echo "or: docker compose --profile warhammer up --build --watch"
