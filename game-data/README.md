# Game data packs

The real rule data of the games (careers, talents, spells, classes, races...) comes from the
published rulebooks: it is **never** committed to the public repositories nor built into the
images. It travels as **data packs**, kept in the private repository `rpg-game-data` and
handed over as zips. Two kinds, per game:

| Pack | Folder in `rpg-game-data` | Content | Made by |
|---|---|---|---|
| rules | `<game>/` | the rules of the game | `export.sh`, from a database |
| demo | `<game>-demo/` | the demo users and a character on the real rules | hand |

These scripts make and load the packs; they contain no data.

| Script | What it does |
|---|---|
| [`export.sh`](export.sh) | reads a database and writes the rules pack of a game |
| [`load.sh`](load.sh) | loads a pack (rules or demo) into an empty installation |
| [`load-game-data.sh`](load-game-data.sh) | runs `load.sh` inside a container, for the `game-data` services of [dev](../dev/compose.yaml) and of the [demo](../demo/compose.yaml) (copied into the zip): with `GAME_DATA=real` loads the rules and demo packs of `/data`, folders or zips, if not loaded yet |

`export.sh` and `load.sh` need `psql` on the PC (package `postgresql-client`); `load.sh` also `unzip` to load a
zip; `export.sh` also `python3` and `tsort`, and the project of the game cloned in
`../projects/` (`dev/setup.sh`).

## What a rules pack contains

```
<game>/
├── manifest    game, schema (last migration), export date, tables and rows
└── rules.sql   the rules: data only
```

- **Rules**: every table of the game's schema that is not reachable from `users` through
  foreign keys, i.e. everything but users, roles of users, characters and their data, and
  `initiative` (the combat in progress). Computed from the schema at every export: a new
  table of rules is included by itself.
- **Tables and columns** come from the Drizzle snapshot of `../projects/<game>-be`, not
  from the source: tables production has but the migrations don't create (warhammer's
  `advancement_costs`, `random_talents`) stay out.
- **Schema version**: a pack fits one schema, the project's last migration at export time
  (`schema_tag` in the manifest). `load.sh` refuses a database at another migration. After a
  migration that changes the rules tables, export the pack again.
- Rows are ordered by id, tables by their foreign keys, ids are kept: exporting the same data
  twice gives the same files, so `git diff` in `rpg-game-data` shows only what changed.

## The demo pack

For development and demos on the real rules: the game users of the demo accounts of
auth-server (`master@demo.local`, `player@demo.local`, password `demo-password`; same
`user_id`) with their game roles, and a ready-made character for the player.

```
<game>-demo/
├── manifest    game, schema (last migration it was written for), tables it fills
└── demo.sql    plain SQL, written by hand
```

- **Rules by name**: `demo.sql` never uses the ids of the rules, it looks them up by name
  (helper functions at the top of the file). A new export of the rules doesn't break it; a
  rule renamed or removed makes the load fail with the missing name.
- **On top of the rules pack**: load the rules first. Only into an installation without users
  of the game.
- **Only where the demo accounts exist**: auth-server creates them in development and in the
  demo bundle (`SEED_DEMO`). Not for production.
- **Schema**: after a migration that changes the tables it fills, update `demo.sql` and
  `schema_tag`/`schema_when` in its manifest (from `drizzle/meta/_journal.json` of the game).
- **Zip**: `cd rpg-game-data && zip -r ~/rpg-data-<game>-demo.zip <game>-demo`.

## Export

From a database at the same migration as `../projects/<game>-be` (update the project first).
Into the clone of `rpg-game-data`, then commit there:

```bash
./export.sh warhammer <database-url> ../../rpg-game-data
./export.sh warhammer <database-url> ../../rpg-game-data --zip ~/rpg-data-warhammer.zip   # also a zip to hand over
```

From production, through an SSH tunnel to the postgres container (on the PC, in another
terminal; the password is `POSTGRES_PASSWORD` in `~/gdr-docker/.env` on the server):

```bash
ssh -i <pem> -N -L 5433:127.0.0.1:5433 admin@<host>
./export.sh warhammer 'postgres://postgres:<password>@127.0.0.1:5433/warhammer' ../../rpg-game-data
```

## Load

Only into an empty installation: its backend has started once (so the migrations created the
tables), and the tables the pack fills have no rows. `load.sh` tells the kind of pack from its
file (`rules.sql` or `demo.sql`). One transaction: on error nothing is loaded. The identity
sequences are moved past the loaded ids.

```bash
./load.sh ~/rpg-data-warhammer.zip <database-url>          # or the warhammer/ folder
./load.sh ~/rpg-data-warhammer-demo.zip <database-url>     # then the demo, if wanted
```

- **New production server**: right after the first deploy, before anybody uses the site (see
  [step 8 of the server setup](../prod/infra/README.md#8-database-and-first-deploy)), through
  the SSH tunnel above.
- **Development**: the environment loads them by itself, see
  [Game data in dev/README.md](../dev/README.md#game-data) (`./start.sh <game> --real`).
- **Demo bundle**: likewise, from its `data` folder, see [demo/README.md](../demo/README.md).

## The first pack of lut

lut has never been in production: its rules exist only in the old dump `lut-dump.sql` (private
repository `rpg-db-dumps`, schema of November 2026). One time, through a throwaway PostgreSQL:
create the `lut` database with the migrations (start lut-be on it once), copy into it the data
of the rules tables from the old dump (`pg_dump --data-only -t characteristics -t races
-t race_modifiers -t race_abilities -t classes -t class_double_dices -t class_abilities
-t class_class_abilities`, without its `setval` lines), then `export.sh lut` from there.
