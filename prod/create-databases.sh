#!/bin/sh
# Run by the postgres container ONLY when its data folder (/srv/gdr/pgdata) is empty, i.e. on
# a new installation: creates the gdr user the services connect with and their databases,
# owned by gdr. The tables come later, from each backend's migrations at its first start.
# Copied to ~/gdr-docker by deploy.sh, mounted into /docker-entrypoint-initdb.d.
set -eu

if [ -z "${GDR_DB_PASSWORD:-}" ]; then
    echo "create-databases.sh: GDR_DB_PASSWORD is empty: set it in ~/gdr-docker/.env" >&2
    exit 1
fi

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres \
    -v gdr_password="$GDR_DB_PASSWORD" <<'EOSQL'
CREATE ROLE gdr LOGIN PASSWORD :'gdr_password';
CREATE DATABASE authentication OWNER gdr;
CREATE DATABASE warhammer OWNER gdr;
CREATE DATABASE lut OWNER gdr;
CREATE DATABASE youtube_stream OWNER gdr;
EOSQL
