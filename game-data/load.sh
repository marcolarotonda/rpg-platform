#!/usr/bin/env bash
# Load a game data pack into a database whose schema the migrations have already created.
# Two kinds of pack, told apart by their file:
#   rules pack  <game>/       manifest + rules.sql   made by export.sh: the rules
#   demo pack   <game>-demo/  manifest + demo.sql    written by hand: the demo users and
#                                                    their characters, on top of the rules
# See README.md.
#
# Usage: ./load.sh <pack-dir|pack.zip> <database-url>
#   pack          the folder of a pack, or its zip
#   database-url  postgres://user:password@host:port/<database> of the target, at the same
#                 migration as the pack (its manifest says which)
#
# Refuses if the target is at another migration or the tables the pack fills already have
# rows: it only fills an empty installation (a demo pack: rules loaded, no users yet).
# Everything in one transaction: on error nothing is loaded.
set -euo pipefail
trap 'echo "$0: failed at line $LINENO" >&2' ERR

[ $# -eq 2 ] || { echo "usage: $0 <pack-dir|pack.zip> <database-url>"; exit 1; }
PACK=$1
DB_URL=$2
command -v psql >/dev/null || { echo "psql not found"; exit 1; }

q() { psql "$DB_URL" -X -v ON_ERROR_STOP=1 -At "$@"; }

if [ -f "$PACK" ]; then
    command -v unzip >/dev/null || { echo "unzip not found"; exit 1; }
    TMP=$(mktemp -d)
    trap 'rm -rf "$TMP"' EXIT
    unzip -q "$PACK" -d "$TMP"
    PACK=$(find "$TMP" -name manifest -printf '%h\n' | head -1)
    [ -n "$PACK" ] || { echo "no manifest in the zip"; exit 1; }
fi
if [ -f "$PACK/manifest" ] && [ -f "$PACK/rules.sql" ]; then
    KIND=rules
elif [ -f "$PACK/manifest" ] && [ -f "$PACK/demo.sql" ]; then
    KIND=demo
else
    echo "$PACK: not a data pack (manifest and rules.sql or demo.sql)"
    exit 1
fi
DATA="$PACK/$KIND.sql"

get() { sed -n "s/^$1=//p" "$PACK/manifest"; }
GAME=$(get game)
SCHEMA_TAG=$(get schema_tag)
SCHEMA_WHEN=$(get schema_when)
TABLES=$(get tables)
if [ "$KIND" = rules ]; then
    echo "pack: rules of $GAME, schema $SCHEMA_TAG, exported $(get exported_at)"
else
    echo "pack: demo users of $GAME, schema $SCHEMA_TAG"
fi

# --- the target must be at the pack's migration and have no data in those tables ---------
db_when=$(q -c "SELECT max(created_at) FROM drizzle.__drizzle_migrations" 2>/dev/null) || {
    echo "the target has no drizzle.__drizzle_migrations: start its backend once, it applies the migrations"
    exit 1
}
[ "$db_when" = "$SCHEMA_WHEN" ] || {
    if [ "$KIND" = rules ]; then
        echo "the target is at migration $db_when, the pack at $SCHEMA_WHEN ($SCHEMA_TAG): export a pack for this schema"
    else
        echo "the target is at migration $db_when, the pack at $SCHEMA_WHEN ($SCHEMA_TAG): update demo.sql and its manifest to this schema"
    fi
    exit 1
}
for t in $TABLES; do
    n=$(q -c "SELECT count(*) FROM public.\"$t\"") || { echo "table $t missing in the target"; exit 1; }
    [ "$n" = 0 ] || { echo "$t already has $n rows: this pack loads only into an empty installation"; exit 1; }
done

# --- load, then move the identity sequences past the loaded ids, in one transaction ------
{
    echo 'BEGIN;'
    cat "$DATA"
    cat <<'EOF'
DO $$
DECLARE r record; m bigint;
BEGIN
    FOR r IN
        SELECT c.relname AS tbl, a.attname AS col,
               pg_get_serial_sequence(format('public.%I', c.relname), a.attname) AS seq
        FROM pg_attribute a
        JOIN pg_class c ON c.oid = a.attrelid
        JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE n.nspname = 'public' AND c.relkind = 'r' AND a.attidentity <> ''
    LOOP
        EXECUTE format('SELECT max(%I) FROM public.%I', r.col, r.tbl) INTO m;
        IF m IS NOT NULL THEN
            PERFORM setval(r.seq, m);
        END IF;
    END LOOP;
END $$;
EOF
    echo 'COMMIT;'
} | psql "$DB_URL" -X -q -v ON_ERROR_STOP=1 >/dev/null

echo "loaded into $(sed -E 's#^postgres(ql)?://([^:@/]+)(:[^@]*)?@#postgres://\2@#' <<<"$DB_URL"):"
for t in $TABLES; do echo "    $t=$(q -c "SELECT count(*) FROM public.\"$t\"")"; done
