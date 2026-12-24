#!/bin/sh
# Creates the databases of the services, owned by the gdr user (created just before by
# create-db-user.sh). Run by the postgres container ONLY when its data folder is empty
# (mounted into /docker-entrypoint-initdb.d as 02-): the first start of a volume in dev/ and
# demo/, a new installation in prod/. The tables come later, from the migrations of each
# backend, which connect as gdr.
#
# One copy for every environment: dev/compose.yaml mounts it, demo/build-bundle.sh copies it
# into the zip, prod/deploy.sh copies it to the server. A new database goes here only.
set -eu

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres <<'EOSQL'
CREATE DATABASE authentication OWNER gdr;
CREATE DATABASE warhammer OWNER gdr;
CREATE DATABASE lut OWNER gdr;
CREATE DATABASE youtube_stream OWNER gdr;
EOSQL
