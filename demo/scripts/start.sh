#!/usr/bin/env bash
# Starts the demo (Linux, macOS): Docker downloads the images the first time, then everything
# runs in the background on http://localhost:8080. Run through the launchers linux/start.sh and
# macos/start.command; stopped by linux/stop.sh, macos/stop.command.
#
# Usage: start.sh [warhammer|lut] [--real]
#   no game     asks which game and which data
#   --real      the real data: the files you received (rpg-data-<game>.zip,
#               rpg-data-<game>-demo.zip) in the data folder of the demo
# Every start begins from scratch: what is running stops, and the database of the chosen mode is
# deleted and created again (what was done in the demo is lost).
set -euo pipefail
# the demo folder, where compose.yaml is
cd "$(dirname "$0")/.."

usage() {
    echo "usage: start.sh [warhammer|lut] [--real]"
    exit 1
}

GAME=
GAME_DATA=mock
for arg in "$@"; do
    case "$arg" in
        warhammer | lut) [ -z "$GAME" ] || usage; GAME=$arg ;;
        --real) GAME_DATA=real ;;
        *) usage ;;
    esac
done
if [ -z "$GAME" ]; then
    echo "Which game?  1) Warhammer   2) L'Ultima Torcia"
    read -r -p "> " answer
    case "$answer" in
        1) GAME=warhammer ;;
        2) GAME=lut ;;
        *) echo "Answer 1 or 2"; exit 1 ;;
    esac
    if [ $# -eq 0 ]; then
        echo "Which data?  1) invented (ready to use)   2) real (the files in the data folder)"
        read -r -p "> " answer
        case "$answer" in
            1) GAME_DATA=mock ;;
            2) GAME_DATA=real ;;
            *) echo "Answer 1 or 2"; exit 1 ;;
        esac
    fi
fi

command -v docker >/dev/null || { echo "Docker is not installed: see https://docs.docker.com/get-docker/"; exit 1; }
docker info >/dev/null 2>&1 || { echo "Docker is not running: start Docker (Docker Desktop) and try again"; exit 1; }
version=$(docker compose version --short 2>/dev/null) || { echo "Docker Compose is missing: update Docker"; exit 1; }
major=${version%%.*}; rest=${version#*.}; minor=${rest%%.*}
if [ "${major#v}" -lt 2 ] || { [ "${major#v}" -eq 2 ] && [ "$minor" -lt 20 ]; }; then
    echo "Docker Compose $version is too old (2.20 or later needed): update Docker"
    exit 1
fi

if [ "$GAME_DATA" = real ]; then
    shopt -s nullglob
    zips=(data/*.zip)
    if [ ! -f "data/$GAME/manifest" ] && [ ${#zips[@]} -eq 0 ]; then
        echo "No real data in the data folder ($(pwd)/data)."
        echo "Copy there the files you received (rpg-data-$GAME.zip and rpg-data-$GAME-demo.zip),"
        echo "then start again. Or choose the invented data."
        exit 1
    fi
fi

export GAME GAME_DATA COMPOSE_PROFILES=$GAME
URL="http://localhost:${DEMO_PORT:-8080}"

# what is running (another game or mode) stops first
COMPOSE_PROFILES=warhammer,lut docker compose down --remove-orphans
# every start from an empty database: the volume of the mode (<project>_<volume> of compose.yaml)
volume=rpg-demo_pgdata-$GAME_DATA
if docker volume inspect "$volume" >/dev/null 2>&1; then
    docker volume rm "$volume" >/dev/null
fi

echo "Starting $GAME with the $([ "$GAME_DATA" = real ] && echo real || echo invented) data."
echo "The first time Docker downloads the images: a few minutes."
if ! docker compose up --detach --wait; then
    echo
    echo "The demo did not start. What went wrong is at the end of this log:"
    docker compose logs --tail 30
    exit 1
fi

echo
echo "Ready: $URL"
echo "Accounts: master@demo.local (game master), player@demo.local (player); password demo-password"
echo "Stop: stop.sh in the linux folder, stop.command in the macos folder"
if command -v xdg-open >/dev/null; then
    xdg-open "$URL" >/dev/null 2>&1 || true
elif command -v open >/dev/null; then
    open "$URL" || true
fi
