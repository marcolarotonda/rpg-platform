# Local development

Everything runs in Docker. Prerequisites: **Docker** with Compose, git.
For the architecture and the projects, see the [main README](../README.md).

## Start

```bash
git clone https://github.com/marcolarotonda/rpg-platform.git
cd rpg-platform/dev
./start.sh warhammer            # or: lut; add --real for the real game data
```

`start.sh` clones the projects the first time, then starts everything; Ctrl+C stops it.
**Every start with `start.sh` begins from scratch**: it deletes the database volume of the chosen
mode, with everything done in it. To keep the data between starts, use Docker Compose directly:

```bash
./setup.sh                                        # clones the projects into ../projects/
docker compose --profile warhammer up --build --watch     # or: --profile lut
```

All the commands in this page run from `dev/`.

## How it works

Each project has a multi-stage `Dockerfile` whose final stage is a production image
(compiled code only, or Nginx for the frontend). [`compose.yaml`](compose.yaml) is for
local development only: each service runs from the `base` stage of its Dockerfile
(all dependencies and the source code) in watch mode, with development credentials
and the ports published on localhost.

The first start builds the images (a few minutes), then auth-server and the game backend
run `npm run db:init`: auth-server creates the JWT keys, each of them applies its database
migrations (see [below](#changing-the-database-schema)) and, on an empty database, adds
the demo data ([invented or real](#game-data)). `./start.sh` does this at every
start, on a new database. With `docker compose up` the database stays, and later starts only
apply the migrations it doesn't have yet.

`start.sh` runs `docker compose up` with `--build` and `--watch`.

`--build` rebuilds the images whose project changed (for example after `./setup.sh`
has pulled new commits): without it Compose reuses the existing images and runs the old
code. With `--watch`, Docker Compose copies every change under `../projects/*/src` into the
containers, where the dev servers reload, rebuilds an image when its `package-lock.json`
changes, and restarts a backend when its `drizzle/` folder (a new migration) changes.

If port 5432 is taken by a local PostgreSQL, choose another one for the container:
`POSTGRES_PORT=5433 docker compose --profile warhammer up --build --watch`, or set it once in
`.env` (copy [`.env.example`](.env.example): Compose reads it by itself).

The ports of the services can be changed the same way: `AUTH_PORT` (3000), `LUT_PORT` (3001),
`YOUTUBE_STREAM_PORT` (3002), `WARHAMMER_PORT` (3003). The app itself only needs port 4200.

## Changing the database schema

The schema of each backend (auth-server, warhammer-be, lut-be) is defined by its Drizzle
models (`src/db/schema*`) and reaches every database through **migrations**: SQL files in
the project's `drizzle/` folder, committed with the code. The same files build the
development database, the test databases and production.

1. Change the models.
2. In the project: `npm run db:generate`. drizzle-kit compares the models with the last
   snapshot (`drizzle/meta/`) and writes `drizzle/NNNN_<name>.sql` with only the change
   (add `-- --name <name>` for a readable name).
3. **Read the SQL**, then commit it with the code that needs it.

Where it gets applied: `db:init` (development, at every start of the container: with
`--watch`, a new file in `drizzle/` restarts it), the integration tests (each test
container), the server itself at startup, before it listens (production, at the deploy), and
the one-shot init containers of the [demo bundle](../demo/README.md) (`dist/src/db/init.js`,
before the server).
Applied migrations are recorded in the table `drizzle.__drizzle_migrations` of each
database; the pending ones run in order, in one transaction: if one fails, none is applied.

Rules:

- **Never edit or delete a migration that is in `main`.** A database that already applied it won't
  run it again: fix things with a new migration. Same for `drizzle/meta/`: drizzle-kit
  writes it.
- **No down migrations**: undoing a change is a new migration that does the opposite.
- **Renames**: drizzle-kit asks whether a column/table is renamed or new. A wrong answer
  generates a `DROP` and the data is lost: check the SQL.
- **Generate when the branch is ready to merge.** Each migration gets a timestamp when it is
  generated (`when` in `drizzle/meta/_journal.json`). The migrator doesn't check which
  migrations a database has run: it runs only those newer than the last one applied. So a
  migration generated earlier but deployed later is skipped, with no error:

  ```
  Dec 1  branch A: generate 0005_add_inventory    (when = Dec 1)
  Dec 3  branch B: generate 0005_add_notes        (when = Dec 3)
  Dec 4  B merged and deployed: last applied = Dec 3
  Dec 6  A merged and deployed: Dec 1 is older than Dec 3 → add_inventory is skipped,
         the backend starts, the inventory table doesn't exist
  ```

  So the order of the migrations must be the order in which the branches reach `main`. If
  another migration gets there first, yours is out of date: discard it and generate it again
  on top of the updated `main`. You lose nothing, because the change is in the models and the
  migration is only derived from them (one written by hand must be carried over by hand).
- **What the models can't express** (triggers, functions, data fixes):
  `npm run db:generate -- --custom --name <name>` creates an empty migration to write by
  hand (e.g. warhammer-be's `0001_group_specialization_triggers.sql`).
- **New table**: add it to the `TRUNCATE` of the integration tests, or its rows leak from a
  test to the next.
- **Never `drizzle-kit push`** against a database that uses migrations: it changes the
  schema without recording anything.

## Files

| File | |
|---|---|
| [`start.sh`](start.sh) | one command: clones the projects the first time, then starts a game with invented or real data |
| [`compose.yaml`](compose.yaml) | PostgreSQL, the services and the frontend in watch mode |
| [`setup.sh`](setup.sh) | clones the projects listed in `repos.txt` into `../projects/`, or updates them (`--no-pull` to skip the update) |
| [`repos.txt`](repos.txt) | the projects and their git URLs |
| [`.env.example`](.env.example) | settings (`GAME_DATA_DIR`, required for the real data; `GAME_DATA`, the host ports): copy to `.env` |

The Compose project is named `rpg-platform` (`name:` in `compose.yaml`): containers and
the database volumes are `rpg-platform*`, not `dev-*`.

## Demo users

Open http://localhost:4200 and log in with one of the demo users:

| Email | Password | Can control the music |
|---|---|---|
| `master@demo.local` | `demo-password` | yes |
| `player@demo.local` | `demo-password` | no |

They already have their game role (*master* and *player*), and the player has a
ready-made character (with the real data: if the demo pack is there, see below). Use the
two users in two browsers (or a private window) to see the shared music player in action.

## Game data

Two modes, chosen at every start:

| Mode | How | Data |
|---|---|---|
| **invented** (default) | `./start.sh warhammer` or `GAME_DATA=mock` | a small set of invented demo data |
| **real** | `./start.sh warhammer --real` or `GAME_DATA=real` | the real rules of the game, from its data packs |

The real rule data (careers, talents, spells, classes, races...) comes from the published
rulebooks and **is not distributed** with the code. Without it the databases get a small
set of **invented demo data**: a few races, classes and careers, talents, equipment, spells
and prayers, with original names and descriptions, enough to try every feature. Each game
backend has it in `src/db/demo/`, auth-server has the demo users in `src/db/demo/users.ts`.
The production images contain it too, for the demo bundle ([demo/README.md](../demo/README.md)),
but the production server never runs it.

**Real data.** Write in `dev/.env` (ignored by git) the folder where your data packs are,
relative to `dev/`. It is required, there is no default folder:

```
GAME_DATA_DIR=../../rpg-game-data
```

It can be the clone of the private repository `rpg-game-data`, or any folder with the zips you
received, as they are:

```
<GAME_DATA_DIR>/
├── rpg-data-warhammer.zip        the rules (required)
└── rpg-data-warhammer-demo.zip   the demo users' game data and a character (optional)
```

At every
`./start.sh <game> --real`, the `game-data-<game>` service loads them into the empty database, after
the backend applied the migrations; then the frontend starts. If `GAME_DATA_DIR` is not set or the rules pack is missing,
the start stops with a message. Packs and loading: [game-data/README.md](../game-data/README.md).

Each mode has its own database volume (`rpg-platform_pgdata-mock`, `rpg-platform_pgdata-real`),
with all the databases of both games (auth too): `./start.sh` deletes only the one of the mode
it starts.

**New packs** (e.g. after a migration): the database loads them only when empty, so start
with `./start.sh warhammer --real`.
