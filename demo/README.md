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
| Windows | in the `windows` folder, double-click `start.bat` |
| macOS | in the `macos` folder, double-click `start.command` (the first time: right click → *Open*) |
| Linux | `linux/start.sh` in a terminal |

It asks which game and which data, then opens **http://localhost:8080** in the browser.
Log in with:

| Account | Password | Role |
|---|---|---|
| `master@demo.local` | `demo-password` | game master |
| `player@demo.local` | `demo-password` | player, with a character |

From a terminal the questions can be skipped: `linux/start.sh warhammer`,
`linux/start.sh lut --real` (Windows: `windows\start.bat warhammer`).

## Stop

`stop.bat` (Windows), `stop.command` (macOS), `stop.sh` (Linux), in the folder of your system.
What you did stays: the next start finds it again. Starting another game, or the other data, stops the running one first.

## Reset

Deletes the changes you made, in both games, and brings the demo back to the initial data.

Run `reset.bat` (Windows), `reset.command` (macOS) or `reset.sh` (Linux), in the folder of your
system, and choose what to delete: what you did with the invented data, with the real data, or
everything. Then start the demo as usual. The files in the `data` folder are not deleted.

From a terminal: `linux/reset.sh mock` (invented data), `real` or `all`; `--yes` skips the
confirmation (Windows: `windows\reset.bat all`).

## The data

- **Invented** (the default): rules, careers, spells and a character written for the demo.
- **Real**: the real rules of the game, which are not public. If you received the files
  (`rpg-data-<game>.zip` with the rules, `rpg-data-<game>-demo.zip` with the characters of the
  demo accounts), copy them, without extracting them, into the `data` folder in the main folder
  of the demo. Then start the demo and choose the real data.

The two kinds of data are kept apart: switching between them loses nothing.

## Problems

### Port 8080 is already in use

Start the demo on another port, from a terminal in the main folder of the demo:

| System | Command |
|---|---|
| Windows (command prompt) | `set DEMO_PORT=8090`, then `windows\start.bat` |
| macOS | `DEMO_PORT=8090 macos/start.command` |
| Linux | `DEMO_PORT=8090 linux/start.sh` |

### Registration and password reset don't work

They send emails, not available in the demo: use the [accounts above](#start).

## How it works

For whoever maintains the demo. The sources are in `demo/` of the rpg-platform repository.

### Images

The demo runs the **production images** from GHCR, the same ones the server pulls. Their tags
are pinned in `.env`, which `build-bundle.sh` creates automatically in the zip (see
[Making the zip](#making-the-zip)).

Each backend image also contains the development init (`src/db/init.ts`, compiled to
`dist/src/db/init.js`) and the invented seed (`src/db/demo/`). Production never runs them; the
demo runs them in a one-shot container per backend, before the server starts.

The images are built for x86-64: on ARM computers (Apple Silicon) Docker emulates them, so they
are slower.

### Services

| Service | What it does |
|---|---|
| `postgres` | one database volume per mode (`pgdata-mock`, `pgdata-real`); no port open on the computer |
| `auth-init` | runs `init.js` of auth-server: creates the JWT keys in the `jwt-keys` volume (first time only), applies the migrations, adds the demo accounts. Runs in both modes, because the real demo packs use these accounts |
| `<game>-init` | runs `init.js` of the game backend: applies the migrations and, with `GAME_DATA=mock` only, adds the invented data |
| `game-data` | with `GAME_DATA=real`, loads the packs in `data/` into the empty game database (`scripts/load-game-data.sh`, `scripts/load.sh`); otherwise does nothing |
| `auth-server`, `youtube-stream`, `<game>-be`, `frontend` | as in production |
| `proxy` | Nginx on `127.0.0.1:8080`: serves the frontend and the APIs from one origin, like the Nginx of the production server (`scripts/nginx.conf`) |

### Launchers

The launchers in `windows/`, `macos/` and `linux/` contain no logic: they call the scripts in
`scripts/`, so each script exists once per shell.

| Action | Windows | macOS, Linux |
|---|---|---|
| start | `scripts/start.ps1` | `scripts/start.sh` |
| reset | `scripts/reset.ps1` | `scripts/reset.sh` |
| stop | `docker compose down`, written directly in `windows/stop.bat` | `scripts/stop.sh` (`docker compose down`) |

The start scripts:

1. set `GAME` (also used as the Compose profile) and `GAME_DATA`;
2. stop whatever is running;
3. run `docker compose up --detach --wait`.

At every start the init containers apply only the new migrations, and add no data to a
database that is not empty.

### Making the zip

From `demo/` in the repository:

```bash
./build-bundle.sh <out-dir>        # writes <out-dir>/rpg-demo-<date>.zip
```

The zip contains:

- `compose.yaml`, this README, the launcher folders and `scripts/`;
- the scripts shared with the other environments, the only files from outside `demo/`:
  `scripts/load-game-data.sh` and `scripts/load.sh` from `game-data/`,
  `scripts/create-db-user.sh` and `scripts/create-databases.sh` from `postgres/`;
- an empty `data/` folder;
- `.env` with the image tags.

By default each tag is the `sha-<commit>` of the image that is `latest` on GHCR at build time,
so a zip keeps running the versions it was made with. To pin a different version:
`AUTH_SERVER_TAG=sha-<commit> ./build-bundle.sh <out-dir>` (likewise `YOUTUBE_STREAM_TAG`,
`WARHAMMER_BE_TAG`, `LUT_BE_TAG`, `FRONTEND_TAG`).

`build-bundle.sh` needs `zip` and Docker with buildx, to read the image tags on GHCR without pulling the images;
running the demo doesn't. The real data is never in the zip.

Make a new zip when one of these changes: `demo/`, the shared scripts, or the images
the demo should show.
