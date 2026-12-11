#!/usr/bin/env bash
# Makes the zip of the demo: the files of this folder, plus what the bundle needs from the rest
# of the repository and the image tags pinned. No real data in it: it is handed over apart.
#
# Usage: ./build-bundle.sh <out-dir>
#   writes <out-dir>/rpg-demo-<date>.zip, with a rpg-demo/ folder inside
#
# Image tags: by default the sha-<commit> tag of what is latest on GHCR now (the bundle then
# keeps running those versions). To pin others: <SERVICE>_TAG=sha-<commit> in the environment,
# e.g. AUTH_SERVER_TAG=sha-ab7d816 ./build-bundle.sh ~/out
#
# Needs: docker (with buildx, to read the images on GHCR without pulling them), jq, zip.
set -euo pipefail

OUT=${1:?usage: build-bundle.sh <out-dir>}
DEMO=$(cd "$(dirname "$0")" && pwd)
ROOT=$(dirname "$DEMO")
REGISTRY=${REGISTRY:-ghcr.io/marcolarotonda}

for tool in docker jq zip; do
    command -v "$tool" >/dev/null || { echo "$tool is missing"; exit 1; }
done
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
ZIP="$OUT/rpg-demo-$(date +%F).zip"
[ ! -e "$ZIP" ] || { echo "$ZIP exists already: remove it or choose another folder"; exit 1; }

# digest of an image (its index) on the registry
digest_of() {
    docker buildx imagetools inspect "$1" --format '{{json .Manifest}}' | jq -r .digest
}

# the sha-<commit> tag of an image: from the environment, or the one of latest
resolve_tag() {
    local image=$1 tag=$2 revision
    if [ -z "$tag" ]; then
        revision=$(docker buildx imagetools inspect "$REGISTRY/$image:latest" \
            --format '{{ index .Image.Config.Labels "org.opencontainers.image.revision" }}')
        [ -n "$revision" ] || { echo "$image:latest has no revision label" >&2; exit 1; }
        tag=sha-${revision:0:7}
        # the CI pushes both tags of a commit together: same image
        if [ "$(digest_of "$REGISTRY/$image:$tag")" != "$(digest_of "$REGISTRY/$image:latest")" ]; then
            echo "$image: $tag is not the image of latest" >&2
            exit 1
        fi
    else
        digest_of "$REGISTRY/$image:$tag" >/dev/null || { echo "$image:$tag not found" >&2; exit 1; }
    fi
    echo "$tag"
}

echo "Image tags ($REGISTRY):"
AUTH_SERVER_TAG=$(resolve_tag rpg-auth-server "${AUTH_SERVER_TAG:-}")
YOUTUBE_STREAM_TAG=$(resolve_tag rpg-youtube-stream "${YOUTUBE_STREAM_TAG:-}")
WARHAMMER_BE_TAG=$(resolve_tag rpg-warhammer-be "${WARHAMMER_BE_TAG:-}")
LUT_BE_TAG=$(resolve_tag rpg-lut-be "${LUT_BE_TAG:-}")
# one tag for the frontend of both games: they are built from the same commit
FRONTEND_TAG=$(resolve_tag rpg-frontend-warhammer "${FRONTEND_TAG:-}")
resolve_tag rpg-frontend-lut "$FRONTEND_TAG" >/dev/null
printf '  %-20s %s\n' auth-server "$AUTH_SERVER_TAG" youtube-stream "$YOUTUBE_STREAM_TAG" \
    warhammer-be "$WARHAMMER_BE_TAG" lut-be "$LUT_BE_TAG" frontend "$FRONTEND_TAG"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
B="$TMP/rpg-demo"
mkdir -p "$B/scripts" "$B/data"

cp "$DEMO"/{compose.yaml,README.md,start.sh,stop.sh,start.command,stop.command,start.bat,stop.bat,start.ps1} "$B/"
cp "$DEMO/scripts/nginx.conf" "$B/scripts/"
cp "$ROOT/dev/load-game-data.sh" "$ROOT/dev/create-databases.sql" "$ROOT/game-data/load.sh" "$B/scripts/"
chmod 755 "$B"/*.sh "$B"/*.command
cat >"$B/.env" <<EOF
# Versions of the images this demo runs (written by build-bundle.sh on $(date +%F))
REGISTRY=$REGISTRY
AUTH_SERVER_TAG=$AUTH_SERVER_TAG
YOUTUBE_STREAM_TAG=$YOUTUBE_STREAM_TAG
WARHAMMER_BE_TAG=$WARHAMMER_BE_TAG
LUT_BE_TAG=$LUT_BE_TAG
FRONTEND_TAG=$FRONTEND_TAG
EOF
cat >"$B/data/README.txt" <<'EOF'
Real data (optional): copy here, as they are, the files you received
(rpg-data-<game>.zip and rpg-data-<game>-demo.zip), then start the demo with the real data.
Without them the demo uses the invented data.
EOF

(cd "$TMP" && zip -qrX "$ZIP" rpg-demo)
echo "Bundle: $ZIP"
