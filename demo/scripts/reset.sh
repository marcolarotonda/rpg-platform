#!/usr/bin/env bash
# Starts the demo over from scratch (Linux, macOS), through the launchers Linux/reset.sh and
# macOS/reset.command: stops it and deletes its saved data, so
# the next start sets it up again (the invented data recreated, the real data reloaded from
# the data folder). The images stay: nothing to download again.
#
# Usage: reset.sh [mock|real|all] [--yes]
#   no argument  asks what to reset
#   mock         what was done with the invented data
#   real         what was done with the real data
#   all          both, and the login keys
#   --yes        no confirmation
set -euo pipefail
# the demo folder, where compose.yaml is
cd "$(dirname "$0")/.."

# the Compose project of compose.yaml (name: rpg-demo): its volumes are <project>_<volume>
PROJECT=rpg-demo

usage() {
    echo "usage: reset.sh [mock|real|all] [--yes]"
    exit 1
}

WHAT=
YES=
for arg in "$@"; do
    case "$arg" in
        mock | real | all) [ -z "$WHAT" ] || usage; WHAT=$arg ;;
        --yes) YES=1 ;;
        *) usage ;;
    esac
done
if [ -z "$WHAT" ]; then
    echo "What do you want to start over?"
    echo "  1) the invented data   2) the real data   3) everything"
    read -r -p "> " answer
    case "$answer" in
        1) WHAT=mock ;;
        2) WHAT=real ;;
        3) WHAT=all ;;
        *) echo "Answer 1, 2 or 3"; exit 1 ;;
    esac
fi

case "$WHAT" in
    mock) volumes=("${PROJECT}_pgdata-mock"); what="the characters and changes made with the invented data" ;;
    real) volumes=("${PROJECT}_pgdata-real"); what="the characters and changes made with the real data" ;;
    all) volumes=("${PROJECT}_pgdata-mock" "${PROJECT}_pgdata-real" "${PROJECT}_jwt-keys"); what="everything done in the demo, with both kinds of data" ;;
esac

command -v docker >/dev/null || { echo "Docker is not installed"; exit 1; }
docker info >/dev/null 2>&1 || { echo "Docker is not running: start Docker (Docker Desktop) and try again"; exit 1; }

if [ -z "$YES" ]; then
    echo "This deletes $what, for both games. It cannot be undone."
    read -r -p "Type yes to continue: " answer
    [ "$answer" = yes ] || { echo "Nothing deleted."; exit 0; }
fi

# the volumes can be deleted only with the demo stopped (any value: only to read compose.yaml)
GAME=warhammer GAME_DATA=mock COMPOSE_PROFILES=warhammer,lut docker compose down --remove-orphans

for v in "${volumes[@]}"; do
    if docker volume inspect "$v" >/dev/null 2>&1; then
        docker volume rm "$v" >/dev/null
        echo "Deleted: $v"
    fi
done
echo "Done: the next start begins from scratch."
