#!/bin/sh
# Creates the gdr user the services connect with, in every environment (dev, demo, prod), so
# they all run with the same permissions: no service uses the postgres superuser.
# Run by the postgres container ONLY when its data folder is empty (mounted into
# /docker-entrypoint-initdb.d as 01-, before create-databases.sh as 02-, which creates the
# databases owned by gdr).
#
# One copy for every environment: dev/compose.yaml mounts it, demo/build-bundle.sh copies it
# into the zip, prod/deploy.sh copies it to the server.
#
# GDR_DB_PASSWORD  password of gdr: fixed in dev/ and demo/ compose.yaml, from ~/gdr-docker/.env
#                  in prod.
set -eu

if [ -z "${GDR_DB_PASSWORD:-}" ]; then
    echo "create-db-user.sh: GDR_DB_PASSWORD is empty (prod: set it in ~/gdr-docker/.env)" >&2
    exit 1
fi

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres \
    -v gdr_password="$GDR_DB_PASSWORD" <<'EOSQL'
CREATE ROLE gdr LOGIN PASSWORD :'gdr_password';
EOSQL
