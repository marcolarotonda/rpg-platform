# Demo of the GDR platform

Try the platform on your computer: Warhammer or L'Ultima Torcia, with a game master and a
player account ready to use. You only need **Docker**; nothing else to install.

## Before the first start

Install [Docker Desktop](https://docs.docker.com/get-docker/) (Windows, macOS) or Docker
Engine with the Compose plugin (Linux), and start it. Docker Compose 2.20 or later is needed:
the start checks it. The first start downloads the images
(about 1 GB of disk): it takes a few minutes.

## Start

Open the folder of your system:

| System | How |
|---|---|
| Windows | in the `Windows` folder, double-click `start.bat` |
| macOS | in the `macOS` folder, double-click `start.command` (the first time: right click → *Open*) |
| Linux | `Linux/start.sh` in a terminal |

It asks which game and which data, then opens **http://localhost:8080** in the browser.
Log in with:

| Account | Password | Role |
|---|---|---|
| `master@demo.local` | `demo-password` | game master |
| `player@demo.local` | `demo-password` | player, with a character |

From a terminal the questions can be skipped: `Linux/start.sh warhammer`,
`Linux/start.sh lut --real` (Windows: `Windows\start.bat warhammer`).

## Stop

`stop.bat` (Windows), `stop.command` (macOS), `stop.sh` (Linux), in the folder of your system.
What you did stays: the next start finds it again. Starting another game, or the other data, stops the running one first.

## Start over

To delete what you did and go back to the initial data: `reset.bat` (Windows), `reset.command`
(macOS), `reset.sh` (Linux), in the folder of your system. It asks what to reset (the invented data, the
real data, or everything) and asks for confirmation; it stops the demo if running. The next
start sets everything up again; the real data is loaded again from the `data` folder.
From a terminal: `Linux/reset.sh mock`, `Linux/reset.sh real`, `Linux/reset.sh all` (add `--yes`
to skip the confirmation; Windows: `Windows\reset.bat all`).

## The data

- **Invented** (the default): rules, careers, spells and a character written for the demo.
- **Real**: the real rules of the game, which are not public. If you received the files
  (`rpg-data-<game>.zip`, `rpg-data-<game>-demo.zip`), copy them as they are into the `data`
  folder next to this file (not the one of your system), then choose the real data. They are loaded the first time.

The two kinds of data are kept apart: switching between them loses nothing.

## Problems

- **Port 8080 already in use**: start with another port, e.g. `DEMO_PORT=8090 Linux/start.sh`
  (Windows, in the command prompt: `set DEMO_PORT=8090` then `Windows\start.bat`).
- **It doesn't start**: the script shows the end of the log. The whole log:
  `docker compose logs` from this folder (the one with `compose.yaml`).
- **Registration and password reset** send emails: not available in the demo, use the
  accounts above.
- **Remove the demo**: `reset` with *everything*, then `docker image prune -a` for the
  images, then this folder.

## How it works

For whoever maintains it (sources: `demo/` in the rpg-platform repository).

The **production images** from GHCR, the same the server pulls, with the tags pinned in `.env`.
Each backend image also contains the development init (`src/db/init.ts`, compiled to
`dist/src/db/init.js`) with the invented seed (`src/db/demo/`): production never runs it, here
a one-shot container per backend runs it before the server.

| Service | What it does |
|---|---|
| `postgres` | one database volume per mode (`pgdata-mock`, `pgdata-real`), no port on the computer |
| `auth-init` | `init.js` of auth-server: JWT keys in the `jwt-keys` volume (the first time), migrations, the demo accounts (both modes: the real demo packs use them) |
| `<game>-init` | `init.js` of the game backend: migrations, the invented data (`GAME_DATA=mock` only) |
| `game-data` | `GAME_DATA=real`: loads the packs of `data/` into the empty game database (`scripts/load-game-data.sh`, `scripts/load.sh`); otherwise nothing |
| `auth-server`, `youtube-stream`, `<game>-be`, `frontend` | as in production |
| `proxy` | Nginx on `127.0.0.1:8080`: the frontend and the APIs on one origin, like the Nginx of the production server (`scripts/nginx.conf`) |

The launchers in `Windows/`, `macOS/`, `Linux/` only run `scripts/start.ps1` (Windows) or
`scripts/start.sh` (macOS, Linux), and likewise for reset (`reset.ps1`, `reset.sh`): the logic
is in one place per shell. Stop is a single `docker compose down`: `scripts/stop.sh` on macOS
and Linux, the commands written directly in `Windows/stop.bat` on Windows.
They set `GAME` (also the Compose profile) and `GAME_DATA`, stop what is running and run
`docker compose up --detach --wait`. At every start the inits apply only the new
migrations and add nothing to a database that is not empty.

The images run on x86-64; on ARM computers (Apple Silicon) Docker emulates them, slower.

**Making the zip**, from `demo/` in the repository:

```bash
./build-bundle.sh <out-dir>        # writes <out-dir>/rpg-demo-<date>.zip
```

It takes `compose.yaml`, this file, the folders of the launchers and `scripts/`, and adds
`scripts/load-game-data.sh` and `scripts/create-databases.sql` (from `dev/`),
`scripts/load.sh` (from `game-data/`), the empty `data/` folder and `.env` with the image
tags: by default the `sha-<commit>` tag of what is `latest` on GHCR when it runs, so a zip
keeps running the versions it was made with. To pin others:
`AUTH_SERVER_TAG=sha-<commit> ./build-bundle.sh <out-dir>` (likewise `YOUTUBE_STREAM_TAG`,
`WARHAMMER_BE_TAG`, `LUT_BE_TAG`, `FRONTEND_TAG`). Needs docker with buildx, jq, zip. Make a
new zip after a change of `demo/`, of the scripts it takes, or of the images that the demo
should show; the real data is never in it.
