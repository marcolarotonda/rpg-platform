# RPG Platform

A web app for running tabletop role-playing campaigns: character sheets, initiative
tracking, dice rolls and a shared music player, for two games:
**Warhammer Fantasy Roleplay** and **L'Ultima Torcia**.

The platform is split into an Angular frontend and four Node.js services.
This repository is the entry point: it describes the architecture and has the scripts
to clone, set up, run and deploy all the projects.

> Personal, non-commercial fan project, not affiliated with Games Workshop, Cubicle 7
> or the publishers of L'Ultima Torcia. The UI is in Italian.

## Features

- **Accounts**: sign-up with email verification, login, password reset.
  JWT access tokens (RS256) plus refresh tokens in an HTTP-only cookie.
- **Game roles**: on first access each user joins the game as *master* or *player*.
- **Character sheets**: creation and management of characters following each game's rules
  (Warhammer: characteristics, skills, talents, careers and career changes,
  weapons and armour, spells, blessings and miracles; computed values like
  wounds, fortune and resolve).
- **Initiative tracker** for combat: the turn order is shared live with every player, through
  Server-Sent Events from the game's backend.
- **Dice roller** with the game's modifiers.
- **Shared music**: a user with the music-control permission plays YouTube tracks and
  everyone hears the same track at the same position, kept in sync with Server-Sent Events.

## Architecture

```mermaid
flowchart LR
    FE["campaign-manager<br/>Angular 21"]

    subgraph Services["Node.js services (Fastify + Drizzle)"]
        AUTH["auth-server<br/>:3000"]
        LUT["lut-be<br/>:3001"]
        YT["youtube-stream<br/>:3002"]
        WH["warhammer-be<br/>:3003"]
    end

    subgraph PG["PostgreSQL 17"]
        DBA[(authentication)]
        DBL[(lut)]
        DBY[(youtube_stream)]
        DBW[(warhammer)]
    end

    FE -- "login, tokens" --> AUTH
    FE -- "REST + SSE" --> LUT
    FE -- "REST + SSE" --> WH
    FE -- "REST + SSE" --> YT

    LUT -. "public key at startup" .-> AUTH
    WH -.-> AUTH
    YT -.-> AUTH

    AUTH --- DBA
    LUT --- DBL
    WH --- DBW
    YT --- DBY
```

- **auth-server** is the only service that issues tokens. It signs them with its RSA
  private key. The other services download the public key at startup and verify
  tokens on their own, without calling auth-server on every request.
- Each game has **its own backend and database**. The frontend is built for one game
  at a time, by swapping the game-specific components at build time
  (Angular `fileReplacements`).
- youtube-stream already connects to its own database, `youtube_stream`, but its schema is
  still empty: it is there for features to come (e.g. the history of the searches, to make the
  next ones easier). For now the playback state lives in memory.
- Account roles (`user`, `admin`, `youtube-stream-control`) live in the auth database
  and travel inside the token. Game roles (`player`, `master`) live in each game's
  database.

## Repositories

| Project | Description | Stack |
|---|---|---|
| [rpg-campaign-manager](https://github.com/marcolarotonda/rpg-campaign-manager) | Frontend | Angular 21 (signals, standalone components), Tailwind CSS 4, daisyUI |
| [rpg-auth-server](https://github.com/marcolarotonda/rpg-auth-server) | Authentication and accounts | Fastify, Drizzle ORM, PostgreSQL, JWT RS256, Resend (email) |
| [rpg-warhammer-fantasy-be](https://github.com/marcolarotonda/rpg-warhammer-fantasy-be) | Warhammer Fantasy Roleplay rules, characters and initiative | Fastify, Drizzle ORM, PostgreSQL, Server-Sent Events |
| [rpg-lut-be](https://github.com/marcolarotonda/rpg-lut-be) | L'Ultima Torcia rules, characters and initiative | Fastify, Drizzle ORM, PostgreSQL, Server-Sent Events |
| [youtube-stream](https://github.com/marcolarotonda/youtube-stream) | Synchronized music playback | Fastify, Server-Sent Events, Drizzle ORM, PostgreSQL (schema still empty) |

All the services are written in TypeScript and use TypeBox schemas for request
validation, Vitest for unit and integration tests, ESLint and Prettier. The integration
tests run against a real PostgreSQL, started in a container by
[Testcontainers](https://testcontainers.com/): they need Docker running.

## Deploy

The platform runs in three ways, for different people:

| Mode | For whom | What it needs | Guide |
|---|---|---|---|
| **Demo** | anyone who wants to try the platform, no technical knowledge needed | Docker and the demo zip | [demo/README.md](demo/README.md) |
| **Development** | whoever works on the code of the projects | Docker and git | [dev/README.md](dev/README.md) |
| **Production** | the maintainer of the public site | the AWS server and its access | [prod/README.md](prod/README.md) |

Demo and development both run on your computer and both offer invented or real data, but
they are not the same thing: the demo runs the published production images as they are,
the development environment builds the projects from their source code and reloads them
at every change.

The real rule data comes from the published rulebooks and is not distributed: by default
demo and development use invented data; whoever has the data packs can use the real ones
([game-data/README.md](game-data/README.md)).

### Demo

A zip with a launcher for Windows, macOS and Linux: no git, no build, nothing to install
but Docker. It starts the production images and opens http://localhost:8080 with a game
master and a player account ready to use; another launcher stops it. Every start begins from
scratch, with the initial data.
The zip is made with `demo/build-bundle.sh`.

### Development

```bash
git clone https://github.com/marcolarotonda/rpg-platform.git
cd rpg-platform/dev
./start.sh warhammer            # or: lut; --real for the real data
```

It clones the projects into `projects/` (ignored by git), builds them and runs them in
Docker in watch mode, on http://localhost:4200, with the same demo accounts.
Every `./start.sh` begins from scratch here too: it deletes and creates again the local database.

### Production

A single AWS EC2 instance. The CI of each project publishes its production image on GitHub
Container Registry; `prod/deploy.sh` has the server pull and restart what changed. Nginx on
the host terminates HTTPS; each backend applies its database migrations at startup.

## Repository layout

```
rpg-platform/
├── README.md
├── dev/                      local development with Docker
│   ├── README.md
│   ├── start.sh              one command: clone, then start a game (invented or real data)
│   ├── compose.yaml
│   ├── setup.sh              clones or updates the projects
│   ├── repos.txt             projects cloned by setup.sh
│   ├── .env.example          optional settings: GAME_DATA, GAME_DATA_DIR, POSTGRES_PORT
│   └── data/                 the real data packs, if you have them (ignored by git)
├── prod/                     production on EC2
│   ├── README.md
│   ├── compose.yaml          copied to the server by deploy.sh
│   ├── deploy.sh             deploy to EC2 (from the PC)
│   ├── update.sh             pull and restart, run on the server by deploy.sh
│   ├── .env.example          the server's .env (passwords, image pins)
│   ├── env/                  examples of the services' settings (*.env.example)
│   └── infra/                setup of a new server: README, Nginx, DNS update, IAM policy, swap, docker group
├── game-data/                export and load the real rule data packs (the data is not here);
│                             its loaders are shared by dev/ and demo/
├── postgres/
│   ├── create-db-user.sh     the gdr user the services connect with, shared by dev/, demo/ and prod/
│   └── create-databases.sh   the databases of the services, owned by gdr, shared likewise
├── demo/                     demo zip: production images, Docker only, no git or build
│   ├── README.md             for whoever tries it (it goes in the zip) and how it works
│   ├── build-bundle.sh       makes the zip
│   ├── compose.yaml
│   ├── windows/, macos/, linux/   the launchers of each system: start, stop
│   └── scripts/              what the launchers run (start, stop: .sh and .ps1), nginx.conf
└── projects/                 created by dev/setup.sh, ignored by git
    ├── auth-server/
    ├── campaign-manager/
    ├── lut-be/
    ├── warhammer-be/
    └── youtube-stream/
```

Each project in `projects/` is its own git repository.
