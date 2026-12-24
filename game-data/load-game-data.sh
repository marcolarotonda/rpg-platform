#!/usr/bin/env bash
# Loads the real data packs inside a container (image postgres:17), through load.sh. Shared by
# the development environment (the game-data-<game> service of dev/compose.yaml, once the
# backend of the game is healthy, i.e. its migrations are applied) and the demo bundle (the
# game-data service of demo/compose.yaml, after the init of the game; build-bundle.sh copies
# this file and load.sh into the zip). Expects load.sh at /game-data/load.sh.
#   GAME_DATA=mock  nothing to do: the backend added the invented demo data
#   GAME_DATA=real  loads the real data packs from /data (in dev: GAME_DATA_DIR, default dev/data/)
#                   into the empty game database: the rules pack (required), then the demo
#                   pack (demo users and a character), if present. Already loaded: nothing.
# A pack in /data is a folder (<game>/, <game>-demo/, as in rpg-game-data) or a zip with it.
#
# Usage (in the container): load-game-data.sh <warhammer|lut>
set -euo pipefail

GAME=${1:?usage: load-game-data.sh <warhammer|lut>}
# the gdr user of the services (postgres/create-db-user.sh); GDR_DB_PASSWORD from compose.yaml
DB_URL="postgres://gdr:${GDR_DB_PASSWORD:?set GDR_DB_PASSWORD}@postgres:5432/$GAME"

case "${GAME_DATA:-mock}" in
    mock) echo "GAME_DATA=mock: invented demo data, nothing to load"; exit 0 ;;
    real) ;;
    *) echo "GAME_DATA=$GAME_DATA: expected mock or real"; exit 1 ;;
esac

# the zips, extracted (no unzip in the image: Perl's core IO::Uncompress::Unzip)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
shopt -s nullglob
for zip in /data/*.zip; do
    perl -MIO::Uncompress::Unzip='$UnzipError' -MFile::Path=make_path -MFile::Basename=dirname -e '
        my ($zip, $out) = @ARGV;
        my $u = IO::Uncompress::Unzip->new($zip) or die "$zip: $UnzipError\n";
        my $status;
        for ($status = 1; $status > 0; $status = $u->nextStream) {
            my $name = $u->getHeaderInfo->{Name};
            die "$zip: unsafe path $name\n" if $name =~ m{^/|(^|/)\.\.(/|$)};
            if ($name =~ m{/$}) { make_path("$out/$name"); next; }
            make_path(dirname("$out/$name"));
            open(my $fh, ">", "$out/$name") or die "$out/$name: $!\n";
            my ($buf, $r);
            print $fh $buf while ($r = $u->read($buf)) > 0;
            die "$zip: $UnzipError\n" if $r < 0;
            close $fh;
        }
        die "$zip: $UnzipError\n" if $status < 0;
    ' "$zip" "$TMP"
done

# the folder of a pack: in /data or in an extracted zip
find_pack() {
    for base in /data "$TMP"; do
        if [ -f "$base/$1/manifest" ]; then
            echo "$base/$1"
            return
        fi
    done
}

# rows in the tables a pack fills: 0 = not loaded yet
rows_of() {
    local total=0 t n
    for t in $(sed -n 's/^tables=//p' "$1/manifest"); do
        n=$(psql "$DB_URL" -X -At -c "SELECT count(*) FROM public.\"$t\"")
        total=$((total + n))
    done
    echo "$total"
}

load() {
    local pack=$1 what=$2
    if [ "$(rows_of "$pack")" != 0 ]; then
        echo "$what of $GAME: already in the database, nothing to load"
        return
    fi
    bash /game-data/load.sh "$pack" "$DB_URL"
}

RULES=$(find_pack "$GAME")
DEMO=$(find_pack "$GAME-demo")
if [ -z "$RULES" ]; then
    echo "GAME_DATA=real, but no rules pack of $GAME in ${DATA_HINT:-the data folder (dev/data/ or GAME_DATA_DIR)}:"
    echo "copy there rpg-data-$GAME.zip (or the $GAME/ folder of rpg-game-data), then start again."
    echo "Or start with the invented data: GAME_DATA=mock."
    exit 1
fi
load "$RULES" rules
if [ -n "$DEMO" ]; then
    load "$DEMO" "demo users"
else
    echo "no demo pack ($GAME-demo) in the data folder: the demo users have no game data in $GAME"
fi
