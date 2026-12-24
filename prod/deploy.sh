#!/usr/bin/env bash
# Deploy one game to the EC2 instance with Docker. The images are built and pushed to
# GHCR by the CI of each project (push to main); this script only updates the server.
# It copies compose.yaml, update.sh (this folder), create-db-user.sh and create-databases.sh
# (../postgres/, shared with dev and demo) to ~/gdr-docker
# and runs update.sh there, all in a single ssh connection. update.sh does the work.
#
# Usage: ./deploy.sh <lut|warhammer> <host> <path-to-pem> [--sync-only]
#   --sync-only  copy the files and write .env, start nothing
#                (new installation: before .env, env/ and certs/ are filled in)
#
# The server runs :latest of every image, unless ~/gdr-docker/.env pins a commit
# (see update.sh). The packages on GHCR are public: no login needed.
set -euo pipefail

REMOTE_USER="${REMOTE_USER:-admin}"
REMOTE_DIR="gdr-docker"   # relative to the remote user's home

usage() {
    echo "usage: $0 <lut|warhammer> <host> <path-to-pem> [--sync-only]"
    exit 1
}

FLAGS=()
ARGS=()
for a in "$@"; do
    case "$a" in
        --sync-only) FLAGS+=("$a") ;;
        -*) echo "unknown flag: $a"; usage ;;
        *) ARGS+=("$a") ;;
    esac
done
[ ${#ARGS[@]} -eq 3 ] || usage

GAME=${ARGS[0]}
HOST=${ARGS[1]}
PEM=${ARGS[2]}
case "$GAME" in
    lut | warhammer) ;;
    *) echo "unknown game: $GAME (expected lut or warhammer)"; exit 1 ;;
esac
[ -f "$PEM" ] || { echo "pem not found: $PEM"; exit 1; }

PROD=$(cd "$(dirname "$0")" && pwd)
ROOT=$(dirname "$PROD")

echo "==> copy compose.yaml, update.sh and the database scripts to $HOST:~/$REMOTE_DIR, run update.sh"
# REGISTRY is passed on only when set here; otherwise update.sh uses its default
remote_cmd="mkdir -p $REMOTE_DIR && tar -x -C $REMOTE_DIR && ${REGISTRY:+REGISTRY=$(printf %q "$REGISTRY") }$REMOTE_DIR/update.sh $GAME ${FLAGS[*]:-}"
tar -cf - -C "$PROD" compose.yaml update.sh -C "$ROOT/postgres" create-db-user.sh create-databases.sh |
    ssh -i "$PEM" -o IdentitiesOnly=yes "$REMOTE_USER@$HOST" "$remote_cmd"
