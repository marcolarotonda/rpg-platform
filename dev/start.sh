#!/usr/bin/env bash
# Start the local environment of a game in one command: clones the projects the first time,
# then everything with Docker (build, watch mode). Stop it with Ctrl+C.
#
# Usage: ./start.sh <warhammer|lut> [--real]
#   (default)  invented demo data
#   --real     the real data of the game: its data packs (rpg-data-<game>.zip and
#              rpg-data-<game>-demo.zip, or the folders of rpg-game-data), in the folder set
#              as GAME_DATA_DIR in .env. Required: there is no default folder
#
# Every start begins from scratch: the database volume of the chosen mode is deleted and created
# again. To keep the data, start without this script:
#   GAME_DATA=<mock|real> docker compose --profile <game> up --build --watch
set -euo pipefail
DEV=$(cd "$(dirname "$0")" && pwd)
cd "$DEV"

usage() {
    echo "usage: $0 <warhammer|lut> [--real]"
    exit 1
}

[ $# -eq 1 ] || [ $# -eq 2 ] || usage
GAME=$1
case "$GAME" in
    warhammer | lut) ;;
    *) usage ;;
esac
GAME_DATA=mock
if [ $# -eq 2 ]; then
    [ "$2" = "--real" ] || usage
    GAME_DATA=real
fi

command -v docker >/dev/null || { echo "Docker is not installed: see https://docs.docker.com/get-docker/"; exit 1; }
docker info >/dev/null 2>&1 || { echo "Docker is not running (or this user can't use it): start Docker and try again"; exit 1; }
docker compose version >/dev/null 2>&1 || { echo "Docker Compose is missing: install the docker compose plugin"; exit 1; }

# the projects, the first time
if [ ! -d "$DEV/../projects/$GAME-be" ]; then
    "$DEV/setup.sh"
fi

# real data: the packs must be there (game-data-<game> checks them in detail)
if [ "$GAME_DATA" = real ]; then
    # from .env, as Docker Compose does (a variable on the command line wins, for both)
    if [ -z "${GAME_DATA_DIR+set}" ] && [ -f .env ]; then
        GAME_DATA_DIR=$(sed -nE 's/^[[:space:]]*GAME_DATA_DIR=//p' .env | tail -n 1 |
            sed -E "s/[[:space:]]+#.*//; s/[[:space:]]+\$//; s/^([\"'])(.*)\1\$/\2/")
    fi
    if [ -z "${GAME_DATA_DIR:-}" ]; then
        echo "GAME_DATA_DIR is not set: the folder of the real data."
        echo "Write it in $DEV/.env, for example:"
        echo "GAME_DATA_DIR=../../rpg-game-data"
        exit 1
    fi
    DATA_DIR=${GAME_DATA_DIR/#\~\//$HOME/}
    shopt -s nullglob
    zips=("$DATA_DIR"/*.zip)
    if [ ! -f "$DATA_DIR/$GAME/manifest" ] && [ ${#zips[@]} -eq 0 ]; then
        echo "No real data of $GAME in $DATA_DIR (GAME_DATA_DIR)."
        echo "Copy there the files you received (rpg-data-$GAME.zip and rpg-data-$GAME-demo.zip),"
        echo "then run again: $0 $GAME --real"
        exit 1
    fi
fi

echo "Starting $GAME with the $([ "$GAME_DATA" = real ] && echo real || echo invented) data."
echo "The first time it takes a few minutes. Then open http://localhost:4200"
echo "Demo accounts: master@demo.local / player@demo.local, password demo-password. Stop: Ctrl+C"
echo
export GAME_DATA

# what is running stops, then the volume of the mode (<project>_<volume> of compose.yaml) goes
docker compose --profile warhammer --profile lut down --remove-orphans
volume=rpg-platform_pgdata-$GAME_DATA
if docker volume inspect "$volume" >/dev/null 2>&1; then
    docker volume rm "$volume" >/dev/null
    echo "Database deleted, starting from scratch: $volume"
fi

exec docker compose --profile "$GAME" up --build --watch
