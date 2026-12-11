#!/usr/bin/env bash
# Runs ON THE SERVER, from ~/gdr-docker (copied there by deploy.sh together with
# compose.yaml). Updates the running services: pulls the images and recreates only the
# containers whose image or definition changed, then waits for their healthchecks.
#
# Usage: ~/gdr-docker/update.sh <lut|warhammer> [--sync-only]
#   --sync-only  only write GAME, COMPOSE_PROFILES and REGISTRY into .env, start nothing
#                (new installation: before .env, env/ and certs/ are filled in)
#
# Run it directly on the server too, e.g. after pinning a tag in .env for a rollback:
#   WARHAMMER_BE_TAG=sha-abc1234   (also AUTH_SERVER_TAG, YOUTUBE_STREAM_TAG,
#                                   LUT_BE_TAG, FRONTEND_TAG; remove the line to go back)
set -euo pipefail

REGISTRY="${REGISTRY:-ghcr.io/marcolarotonda}"
PGDATA_DIR=/srv/gdr/pgdata

usage() {
    echo "usage: $0 <lut|warhammer> [--sync-only]"
    exit 1
}

SYNC_ONLY=false
GAME=""
for a in "$@"; do
    case "$a" in
        --sync-only) SYNC_ONLY=true ;;
        -*) echo "unknown flag: $a"; usage ;;
        *) [ -z "$GAME" ] || usage; GAME=$a ;;
    esac
done
case "$GAME" in
    lut) OTHER=warhammer ;;
    warhammer) OTHER=lut ;;
    "") usage ;;
    *) echo "unknown game: $GAME (expected lut or warhammer)"; exit 1 ;;
esac
SERVICES=(auth-server "$GAME-be" youtube-stream)

cd "$(dirname "$0")"
DIR=$(pwd)

docker info >/dev/null 2>&1 || {
    echo "docker not usable by $(id -un): see prod/README.md, 'Docker on the server'"
    exit 1
}

echo "==> write .env"
# .env keeps POSTGRES_PASSWORD and the *_TAG pins; only these keys are rewritten
touch .env
chmod 600 .env
sed -i '/^REGISTRY=/d; /^GAME=/d; /^COMPOSE_PROFILES=/d' .env
printf 'REGISTRY=%s\nGAME=%s\nCOMPOSE_PROFILES=%s\n' "$REGISTRY" "$GAME" "$GAME" >>.env

if $SYNC_ONLY; then
    echo "Files in place, nothing started (--sync-only)."
    exit 0
fi

# checks before starting anything
grep -q '^POSTGRES_PASSWORD=.' .env || { echo "set POSTGRES_PASSWORD in $DIR/.env"; exit 1; }
if ! sudo test -f "$PGDATA_DIR/PG_VERSION"; then
    # new installation: postgres initializes the folder and runs create-databases.sh, which
    # needs the password of the gdr user (the same one as in env/*.env DATABASE_URL)
    grep -q '^GDR_DB_PASSWORD=.' .env || { echo "$PGDATA_DIR is empty (new installation): set GDR_DB_PASSWORD in $DIR/.env"; exit 1; }
    echo "$PGDATA_DIR is empty: new installation, the databases will be created"
fi
for s in "${SERVICES[@]}"; do
    [ -f "env/$s.env" ] || { echo "$DIR/env/$s.env missing"; exit 1; }
done
pins=$(grep -E '^[A-Z_]+_TAG=' .env || true)
[ -z "$pins" ] || { echo "pinned in .env:"; echo "$pins" | sed 's/^/    /'; }

echo "==> pull images"
if ! docker compose pull --quiet; then
    echo "pull failed. Missing image: has the project's CI pushed it (push to main)?"
    echo "A private package (a new one is private): make it public, or docker login ghcr.io on the server."
    exit 1
fi

echo "==> docker compose up"
# the other game's backend has an inactive profile: up would leave it running
docker compose --profile "$OTHER" rm -sf "$OTHER-be" >/dev/null 2>&1 || true
if ! docker compose up -d --remove-orphans --wait --wait-timeout 180; then
    docker compose ps -a
    docker compose logs --tail 20
    exit 1
fi
docker compose ps --format 'table {{.Service}}\t{{.Image}}\t{{.Status}}'

echo "==> remove unused images"
# only ours (they carry the source label set by the CI); every version stays on GHCR
docker image prune -af --filter label=org.opencontainers.image.source >/dev/null

echo
echo "Done ($GAME)."
