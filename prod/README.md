# Production

For the architecture and the projects, see the [main README](../README.md). Every command in this page runs **from the PC, in the `prod/` folder**, unless it says *on the server*.

A single EC2 instance (t3.micro, Debian 13). Nginx, certbot and the DNS update stay on the host; PostgreSQL, the backends and the frontend run in Docker (`deploy.sh`, `compose.yaml`). The CI of each project builds the images and pushes them to GitHub Container Registry (GHCR); the server pulls them (the micro instance doesn't have enough RAM to build). In production since 7 December 2026.

To prepare a new server (AWS, Docker, swap, DNS, certificate, Nginx, database), see
[infra/README.md](infra/README.md). This page is about deploying and running it.

Schema changes reach production through the projects' database migrations, applied by the
backends at startup: see [Database migrations](#database-migrations).

On the PC: `ssh` and `tar` (`deploy.sh`). Docker on the PC is only needed for development, not for deploying: the CI builds the images.

## Images (project CI)

Each project's `ci.yml` runs on every push, on any branch. After the `check` job (lint, tests):

- `image` (`build` in the frontend), on every branch except `main`: checks that the image builds, without pushing and with read-only permissions;
- `publish`, only on pushes to `main`: builds and pushes to GHCR with two tags, `sha-<commit>` (immutable) and `latest`. It is the only job with `packages: write`.

| Package | Repository |
|---|---|
| `ghcr.io/marcolarotonda/rpg-auth-server` | rpg-auth-server |
| `ghcr.io/marcolarotonda/rpg-warhammer-be` | rpg-warhammer-fantasy-be |
| `ghcr.io/marcolarotonda/rpg-lut-be` | rpg-lut-be |
| `ghcr.io/marcolarotonda/rpg-youtube-stream` | youtube-stream |
| `ghcr.io/marcolarotonda/rpg-frontend-warhammer`, `rpg-frontend-lut` | rpg-campaign-manager |

The `publish` job uses the workflow's `GITHUB_TOKEN`, no personal token. The first push from each repository creates the package and links it to the repository, which can then write to it: that's why the packages must be created by the CI and not by a manual push (a package created by hand needs the repository to be given access in *Package settings → Manage Actions access*).

The packages are **public**: the server pulls without logging in, and the images contain only compiled code (no `.env`, keys or data). A new package is created private: make it public (package page → *Package settings → Change visibility*), or the deploy fails on the pull.

## Deploy

```bash
./deploy.sh <lut|warhammer> <host> <pem> [--sync-only]
```

Copies `compose.yaml`, `update.sh` and `create-databases.sh` to `~/gdr-docker/` and runs `update.sh` there, in a single ssh connection. `update.sh` does the work on the server: it writes `REGISTRY`, `GAME` and `COMPOSE_PROFILES` into `~/gdr-docker/.env`, checks the prerequisites (Postgres password, data folder, `env/*.env`), runs `docker compose pull` + `up` (it recreates only the containers whose image or definition changed and waits for the healthchecks) and removes the images no longer used. With `--sync-only` it only copies the files and writes `.env` (new installation, before `.env`, `env/` and `certs/` are filled in: see [infra/README.md](infra/README.md#7-application-configuration)).

The services can stay up: there is no need to stop anything before a deploy. A recreated container is down for a few seconds, until its healthcheck passes; the others keep running.

```bash
./deploy.sh warhammer example.com ~/.ssh/my-key.pem
```

So, to update production: push to the project's `main`, green CI, `deploy.sh`.

**Rollback**: the server runs `latest` of every image, unless a commit is pinned in `~/gdr-docker/.env`:

```bash
WARHAMMER_BE_TAG=sha-abc1234     # also AUTH_SERVER_TAG, YOUTUBE_STREAM_TAG, LUT_BE_TAG, FRONTEND_TAG
```

then run `deploy.sh` again from the PC, or `~/gdr-docker/update.sh warhammer` on the server. To go back to `latest`, remove the line. The `sha-<commit>` tags are listed on the package page on GitHub. `update.sh` prints the pinned tags on every run.

The containers have `restart: unless-stopped`: they come back on their own every time the instance starts.

## Database migrations

Each backend image contains its migrations (`drizzle/`, see
[Changing the database schema](../dev/README.md#changing-the-database-schema)) and applies the
pending ones at startup, before it listens: a deploy that brings a new migration updates the
schema by itself. The applied ones are recorded in `drizzle.__drizzle_migrations` of each
database. On the server:

```bash
cd ~/gdr-docker && docker compose exec postgres psql -U postgres -d warhammer -c "SELECT id, created_at FROM drizzle.__drizzle_migrations ORDER BY id"
```

- **A migration fails**: it runs in a transaction, so the schema and the data stay as they
  were; the backend exits and keeps restarting, and `update.sh` stops after the healthcheck
  timeout showing its logs. Pin the previous image (`<SERVICE>_TAG=sha-...` in `.env`) and
  deploy again, then fix the migration in the project.
- **Rollback of an image does not undo its migrations**: the older code runs on the newer
  schema. Fine for added tables/columns; for anything that removes or renames, the migration
  must be planned so that the previous version still works, or rolled forward with a new one.
- **Backup** before a deploy that brings a migration which changes or deletes data (see
  *Backup* below).
- The production schema has a few differences from the models that are kept on purpose:
  warhammer's `advancement_costs` and `random_talents` tables (future features, not in the
  models), table comments, and different constraint names in auth and warhammer.
- The `lut` database is still empty (the game is not deployed): the first start of lut-be
  creates the schema; the rule data has then to be loaded and the identity sequences moved
  past the loaded ids.

## On the server

```
~/gdr-docker/
├── compose.yaml                # copied by the deploy (compose.yaml in this folder)
├── update.sh                   # copied by the deploy (update.sh in this folder)
├── create-databases.sh         # copied by the deploy: run by postgres on an empty data folder only
├── .env                        # POSTGRES_PASSWORD, GDR_DB_PASSWORD, *_TAG (by hand); REGISTRY, GAME, COMPOSE_PROFILES (by the deploy)
├── env/<service>.env           # production configuration, ONLY on the server (chmod 600)
└── certs/                      # auth-server JWT keys

/etc/update-dns.env             # DOMAIN and HOSTED_ZONE_ID for update-dns.service

/srv/gdr/pgdata/                # PostgreSQL files (bind mount)
```

The database files are in a **bind mount**, not in a named volume: `docker compose down -v` doesn't delete them. They survive instance stop/start and reboots; they are lost only when the instance is terminated (or the folder is deleted).

The ports are published on `127.0.0.1` only: 3000-3003 the backends, 8080 the frontend (where Nginx proxies `/`), 5433 PostgreSQL for psql/DBeaver through an ssh tunnel (`ssh -L 5433:127.0.0.1:5433 ...`).

```bash
cd ~/gdr-docker
docker compose ps                         # status
docker compose logs -f warhammer-be       # logs (rotated: 3 files of 10 MB)
docker compose restart auth-server
docker compose exec postgres psql -U postgres -d warhammer
docker stats --no-stream                  # RAM per container
```

Backup, from the PC into `dumps/` at the repository root (ignored by git: the dump contains the
users' data):

```bash
ssh -i <pem> admin@<host> 'cd gdr-docker && docker compose exec -T postgres pg_dumpall -U postgres' > ../dumps/gdr-$(date +%F).sql
```

## DNS and certificates (automatic)

The public IP changes every time the instance starts (no Elastic IP, so as not to pay for it while the instance is off).
At every boot `update-dns.service`:

1. reads the new IP from the instance metadata and updates the A record of the domain on Route 53 (TTL 60s); domain and hosted zone are in `/etc/update-dns.env`;
2. runs `certbot renew`: it renews the Let's Encrypt certificate only if it expires within 30 days, then reloads Nginx.

`certbot.timer` stays enabled as a fallback (twice a day, while the instance is on).

Installation (IAM role `ec2-gdr`, `update-dns` unit, first certificate): [infra/README.md](infra/README.md).

The server set up before 8 December 2026 has domain and zone written inside its
`/usr/local/bin/update-dns.sh`: to install the current script there, create `/etc/update-dns.env`
first ([step 5](infra/README.md#5-nginx-certbot-and-dns-update)).

Useful checks on the server:

```bash
journalctl -u update-dns -b --no-pager   # what happened at the last boot
sudo certbot certificates                # certificate expiry
sudo certbot renew --dry-run             # simulates the full renewal
```
