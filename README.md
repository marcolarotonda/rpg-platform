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
- **Initiative tracker** for combat.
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
    FE -- "REST" --> LUT
    FE -- "REST" --> WH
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
- Account roles (`user`, `admin`, `youtube-stream-control`) live in the auth database
  and travel inside the token. Game roles (`player`, `master`) live in each game's
  database.

## Repositories

| Project | Description | Stack |
|---|---|---|
| [rpg-campaign-manager](https://github.com/marcolarotonda/rpg-campaign-manager) | Frontend | Angular 21 (signals, standalone components), Tailwind CSS 4, daisyUI |
| [rpg-auth-server](https://github.com/marcolarotonda/rpg-auth-server) | Authentication and accounts | Fastify, Drizzle ORM, PostgreSQL, JWT RS256, Resend (email) |
| [rpg-warhammer-fantasy-be](https://github.com/marcolarotonda/rpg-warhammer-fantasy-be) | Warhammer Fantasy Roleplay rules and characters | Fastify, Drizzle ORM, PostgreSQL |
| [rpg-lut-be](https://github.com/marcolarotonda/rpg-lut-be) | L'Ultima Torcia rules and characters | Fastify, Drizzle ORM, PostgreSQL |
| [youtube-stream](https://github.com/marcolarotonda/youtube-stream) | Synchronized music playback | Fastify, Server-Sent Events |

All the services are written in TypeScript and use TypeBox schemas for request
validation, Vitest for unit and integration tests (against a real PostgreSQL),
ESLint and Prettier.

## Run it locally

Everything runs in Docker (prerequisites: Docker with Compose, git):

```bash
git clone https://github.com/marcolarotonda/rpg-platform.git
cd rpg-platform/dev
./start.sh warhammer            # or: lut
```

Then open http://localhost:4200 and log in as `master@demo.local` or `player@demo.local`
(password `demo-password`). The databases start with invented demo data: the real rule
data from the rulebooks is not distributed. Whoever has its data packs puts them in
`dev/data/` and starts with `./start.sh warhammer --real` (see
[game-data/README.md](game-data/README.md)).

Details (watch mode, resetting the database, demo users and data) in
[dev/README.md](dev/README.md).

**Just trying it, without git or a build**: the demo zip runs the production images with
Docker only, through a launcher for Windows, macOS and Linux, on http://localhost:8080. It is
made with `demo/build-bundle.sh`, see [demo/README.md](demo/README.md).

## Deploy

Production runs on a single AWS EC2 instance (t3.micro, Debian 13):

- The CI of each project builds its production image and pushes it to GitHub
  Container Registry on every push to `main` (tags `latest` and `sha-<commit>`).
  `prod/deploy.sh` has the server pull and restart what changed (`prod/update.sh`); pinning a
  `sha-<commit>` rolls a service back. The instance never builds (too little RAM). [`prod/compose.yaml`](prod/compose.yaml) runs PostgreSQL,
  the services and the frontend, with the database files in a bind mount on the host.
- Nginx stays on the host: it terminates HTTPS (Let's Encrypt) and proxies `/` to the
  frontend container and `/auth`, `/lut`, `/warhammer` and `/youtube_stream` to the
  services, all published on 127.0.0.1 only.
- Each backend applies its database migrations at startup: the schema changes ship with
  the code ([how to change the schema](dev/README.md#changing-the-database-schema),
  [in production](prod/README.md#database-migrations)).
- At every boot a systemd unit updates the Route 53 DNS record with the new public IP
  and renews the certificate if needed (no Elastic IP to pay for while the instance is off).

Setup, deploy, rollback and server operations in [prod/README.md](prod/README.md).

## Repository layout

```
rpg-platform/
├── README.md
├── dev/                      local development with Docker
│   ├── README.md
│   ├── start.sh              one command: clone, then start a game (invented or real data)
│   ├── compose.yaml
│   ├── create-databases.sql  database creation for the local postgres container
│   ├── load-game-data.sh     loads the real data packs (the game-data-<game> service)
│   ├── setup.sh              clones or updates the projects
│   ├── repos.txt             projects cloned by setup.sh
│   ├── .env.example          optional settings: GAME_DATA, GAME_DATA_DIR, POSTGRES_PORT
│   └── data/                 the real data packs, if you have them (ignored by git)
├── prod/                     production on EC2
│   ├── README.md
│   ├── compose.yaml          copied to the server by deploy.sh
│   ├── deploy.sh             deploy to EC2 (from the PC)
│   ├── update.sh             pull and restart, run on the server by deploy.sh
│   ├── create-databases.sh   gdr user and databases, on a new installation
│   ├── .env.example          the server's .env (passwords, image pins)
│   ├── env/                  examples of the services' settings (*.env.example)
│   └── infra/                setup of a new server: README, Nginx, DNS update, IAM policy, swap, docker group
├── game-data/                export and load the real rule data packs (the data is not here)
├── demo/                     demo zip: production images, Docker only, no git or build
│   ├── README.md             for whoever tries it (it goes in the zip) and how it works
│   ├── build-bundle.sh       makes the zip
│   ├── compose.yaml
│   ├── Windows/, macOS/, Linux/   the launchers of each system: start, stop, reset
│   └── scripts/              what the launchers run (start, stop, reset: .sh and .ps1), nginx.conf
└── projects/                 created by dev/setup.sh, ignored by git
    ├── auth-server/
    ├── campaign-manager/
    ├── lut-be/
    ├── warhammer-be/
    └── youtube-stream/
```

Each project in `projects/` is its own git repository.
