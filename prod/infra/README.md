# Server setup

How to set up production on a new EC2 instance, from scratch: nothing is copied from another
server. Deploying, rollback and day-to-day operations are in the
[production README](../README.md).

The steps are in order: several of them depend on the previous ones (the certificate needs
the DNS, the DNS needs the IAM role, Nginx needs the certificate). Commands marked *from the
PC* run in the `prod/` folder; the others run *on the server* (`ssh -i <pem> admin@<host>`).

Two values identify the site, used in several steps. Set them in the shell (on the PC and,
when needed, on the server) before running the commands:

```bash
DOMAIN=example.com                 # the domain of the site
HOSTED_ZONE_ID=Z0123456789ABCDEF   # its Route 53 hosted zone (Route 53 → Hosted zones)
```

> **Only one instance may run `update-dns`** for a domain. With the service enabled on two
> instances, the domain points to whichever started last. Before step 5, disable it on any
> other instance (`sudo systemctl disable --now update-dns`) or remove its IAM role.

> **Game rule data**: the migrations create the schema, not the rules (careers, talents,
> classes...): they come from the published rulebooks and are not distributed. They are
> loaded from a data pack at step 8 (see [game-data](../../game-data/README.md)).

## Files

| File | What it is | Used |
|---|---|---|
| [`iam-policy-update-dns.json.template`](iam-policy-update-dns.json.template) | IAM policy: change the domain's A record on Route 53 (`__HOSTED_ZONE_ID__` to replace) | step 2, in AWS |
| [`setup-swap.sh`](setup-swap.sh) | creates a swap file, low swappiness | step 3, once (safe to re-run) |
| [`setup-docker-group.sh`](setup-docker-group.sh) | adds `admin` to the `docker` group | step 4, once (safe to re-run) |
| [`update-dns.sh`](update-dns.sh), [`update-dns.service`](update-dns.service), [`update-dns.env.example`](update-dns.env.example) | points the domain to the instance's IP and renews the certificate; domain and zone in `/etc/update-dns.env` | installed at step 5, then **run by systemd at every boot** |
| [`nginx-gdr.conf.template`](nginx-gdr.conf.template) | Nginx: HTTPS and proxy to the containers (`__DOMAIN__` to replace) | installed at step 6 (again whenever it changes) |
| [`../.env.example`](../.env.example), [`../env/`](../env) | the deploy's `.env` and the services' settings | step 7 |
| [`../../postgres/create-db-user.sh`](../../postgres/create-db-user.sh), [`../../postgres/create-databases.sh`](../../postgres/create-databases.sh) | create the `gdr` user, then the databases owned by it, on an empty data folder | step 8, by itself |

## 1. EC2 instance

- t3.micro (x86_64), Debian 13, the usual key pair.
- Security group: inbound 22, 80, 443.
- No Elastic IP: the public IP changes at every start and `update-dns` follows it.

## 2. IAM role (AWS console)

1. The policy, limited to the domain's hosted zone. From the PC, print it with the zone id:
   ```bash
   sed "s/__HOSTED_ZONE_ID__/$HOSTED_ZONE_ID/" infra/iam-policy-update-dns.json.template
   ```
   IAM → Policies → Create policy → JSON: paste it. Name: `gdr-update-dns`.
2. IAM → Roles → Create role → trusted entity *AWS service*, use case *EC2* → attach
   `gdr-update-dns`. Name: `ec2-gdr`.
3. EC2 → the instance → Actions → Security → Modify IAM role → `ec2-gdr`.

The AWS CLI on the instance uses the role's credentials by itself: no `aws configure`.
It is already in the Debian images for EC2 (package `awscli`).

## 3. Swap

With 1 GB of RAM a swap file is the safety net. `setup-swap.sh` creates `/swapfile` (1 GB by
default), adds it to `/etc/fstab` and sets `vm.swappiness=10` (swap used only when RAM is
almost full). From the PC:

```bash
ssh -i <pem> admin@<host> 'sudo bash -s' < infra/setup-swap.sh          # 1 GB
ssh -i <pem> admin@<host> 'sudo bash -s -- 2G' < infra/setup-swap.sh    # different size
```

## 4. Docker

Docker Engine from the official repository ([docs](https://docs.docker.com/engine/install/debian/)), on the server:

```bash
sudo apt-get update && sudo apt-get install -y ca-certificates curl
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian $(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
  | sudo tee /etc/apt/sources.list.d/docker.list
sudo apt-get update && sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin
```

Then `admin` in the `docker` group, to use `docker` without sudo as the deploy does (the group
is root-equivalent, but `admin` already has passwordless sudo). From the PC:

```bash
ssh -i <pem> admin@<host> 'sudo bash -s' < infra/setup-docker-group.sh   # then log out and back in
```

The images are public packages on GitHub Container Registry: no `docker login` needed.

## 5. Nginx, certbot and DNS update

Packages, on the server:

```bash
sudo apt-get install -y nginx certbot
```

Domain and hosted zone for `update-dns`, on the server (with `DOMAIN` and `HOSTED_ZONE_ID` set
as above):

```bash
printf 'DOMAIN=%s\nHOSTED_ZONE_ID=%s\n' "$DOMAIN" "$HOSTED_ZONE_ID" | sudo tee /etc/update-dns.env
sudo chmod 644 /etc/update-dns.env
```

`update-dns.sh` and its systemd unit. From the PC:

```bash
scp -i <pem> infra/update-dns.sh infra/update-dns.service admin@<host>:
ssh -i <pem> admin@<host> 'sudo install -m 755 -o root -g root ~/update-dns.sh /usr/local/bin/update-dns.sh \
  && sudo install -m 644 -o root -g root ~/update-dns.service /etc/systemd/system/update-dns.service \
  && rm ~/update-dns.sh ~/update-dns.service \
  && sudo systemctl daemon-reload && sudo systemctl enable --now update-dns'
```

From now on the domain points to this instance. Check on the server:

```bash
journalctl -u update-dns -b --no-pager   # "done: <domain> -> <IP>"
```

The record's TTL is 60s: wait a minute before the next step.

## 6. Certificate and Nginx configuration

The Nginx configuration needs the certificate, and certbot's webroot mode needs that
configuration: the first certificate is obtained in standalone mode (certbot itself listens on
port 80, with Nginx stopped), then the renewal is switched to webroot, which works with Nginx
running. The deploy hook reloads Nginx after every renewal, so it serves the new certificate.

From the PC, the configuration with the domain filled in:

```bash
sed "s/__DOMAIN__/$DOMAIN/g" infra/nginx-gdr.conf.template > /tmp/gdr.conf
scp -i <pem> /tmp/gdr.conf admin@<host>: && rm /tmp/gdr.conf
```

On the server (with `DOMAIN` set):

```bash
sudo systemctl stop nginx
sudo certbot certonly --standalone -d "$DOMAIN" --deploy-hook "systemctl reload nginx"   # asks for an email and the terms
sudo mkdir -p /var/www/certbot
sudo install -m 644 -o root -g root ~/gdr.conf /etc/nginx/conf.d/gdr.conf && rm ~/gdr.conf
sudo rm -f /etc/nginx/sites-enabled/default /etc/nginx/conf.d/default.conf
sudo nginx -t && sudo systemctl start nginx
sudo certbot reconfigure --cert-name "$DOMAIN" --webroot -w /var/www/certbot --deploy-hook "systemctl reload nginx"
sudo certbot renew --dry-run
```

The sample site is removed because it would also listen on port 80: `sites-enabled/default` with
the Debian package, `conf.d/default.conf` with the nginx.org one. Nginx must be started by
systemd, not by hand with `sudo nginx`: otherwise `systemctl reload nginx` (also used by the
certificate renewal) doesn't see it.

When the template changes later, only the install and reload are needed (from the PC):

```bash
sed "s/__DOMAIN__/$DOMAIN/g" infra/nginx-gdr.conf.template > /tmp/gdr.conf
scp -i <pem> /tmp/gdr.conf admin@<host>: && rm /tmp/gdr.conf
ssh -i <pem> admin@<host> 'sudo install -m 644 -o root -g root ~/gdr.conf /etc/nginx/conf.d/gdr.conf && rm ~/gdr.conf && sudo nginx -t && sudo systemctl reload nginx'
```

## 7. Application configuration

Everything lives in `~/gdr-docker` on the server (see [the production README](../README.md#on-the-server)).
First the deploy files, without starting anything. From the PC:

```bash
./deploy.sh warhammer <host> <pem> --sync-only
```

**`~/gdr-docker/.env`**, from [`../.env.example`](../.env.example): two new passwords, written only
if missing. On the server:

```bash
cd ~/gdr-docker && umask 077
for v in POSTGRES_PASSWORD GDR_DB_PASSWORD; do
    grep -q "^$v=." .env 2>/dev/null || echo "$v=$(openssl rand -hex 24)" >> .env
done
chmod 600 .env
```

`POSTGRES_PASSWORD` is the container's superuser, `GDR_DB_PASSWORD` the user the services connect
with. Both are used only when the database is created (step 8): changing them later in `.env`
has no effect (it takes `ALTER USER ... PASSWORD ...`).

**`~/gdr-docker/env/<service>.env`**: one per service, from the examples in [`../env/`](../env):
`auth-server`, `youtube-stream` and the game's backend (`warhammer-be` or `lut-be`). From the PC:

```bash
ssh -i <pem> admin@<host> 'mkdir -p -m 700 ~/gdr-docker/env'
scp -i <pem> env/auth-server.env.example env/youtube-stream.env.example env/warhammer-be.env.example \
    admin@<host>:gdr-docker/env/          # lut: env/lut-be.env.example
```

Then on the server rename them (drop `.example`), fill in the values and `chmod 600 env/*.env`:

- `DATABASE_URL`: `<GDR_DB_PASSWORD>` is the value in `.env` (`grep GDR_DB_PASSWORD .env`);
- `FRONTEND_URL`: `https://<domain>`;
- auth-server only: `RESEND_API_KEY` and `RESEND_MAIL`, from a [Resend](https://resend.com)
  account whose sending domain is verified.

`SERVER_PORT`, `API_PREFIX` and `AUTH_SERVICE_URL` are already set in `compose.yaml`.

**`~/gdr-docker/certs/`**: the RSA key pair auth-server signs the tokens with (RS256); the other
services download the public key from auth-server at startup. On the server:

```bash
cd ~/gdr-docker && mkdir -p -m 700 certs
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out certs/private.key
openssl pkey -in certs/private.key -pubout -out certs/public.key
chmod 600 certs/private.key && chmod 644 certs/public.key
```

The container reads them as its user `node`, uid 1000: the same uid as `admin` on the Debian
images for EC2 (`id -u`), so `chmod 600` on files owned by `admin` is enough. New keys later only
make every user log in again.

## 8. Database and first deploy

Nothing to do by hand. From the PC:

```bash
./deploy.sh warhammer <host> <pem>
```

On the empty `/srv/gdr/pgdata` the postgres container initializes the cluster and runs
[`create-db-user.sh`](../../postgres/create-db-user.sh), the `gdr` user with `GDR_DB_PASSWORD`, then
[`create-databases.sh`](../../postgres/create-databases.sh), the databases `authentication`, `warhammer`, `lut` and `youtube_stream`, owned by `gdr`. Then each
backend applies its migrations at startup and creates its tables (see
[Database migrations](../README.md#database-migrations)). `update.sh` refuses to start on an
empty data folder if `GDR_DB_PASSWORD` is missing from `.env`.

Then the game's rules, from its data pack (the zip, or the folder in `rpg-game-data`), before
anybody uses the site. From the PC, in the `game-data/` folder of the repository, through an
SSH tunnel to the postgres container (another terminal; the password is `POSTGRES_PASSWORD` in
`~/gdr-docker/.env`):

```bash
ssh -i <pem> -N -L 5433:127.0.0.1:5433 admin@<host>
./load.sh <rpg-data-warhammer.zip> 'postgres://postgres:<password>@127.0.0.1:5433/warhammer'
```

It refuses if the pack was exported for another migration: export it again from a database at
the current one (see [game-data](../../game-data/README.md)).

If something goes wrong before the first successful start, start the database over:
`cd ~/gdr-docker && docker compose down && sudo rm -rf /srv/gdr/pgdata`, then deploy again.

## 9. Checks

The site from the browser (sign-up with a real email, login, character sheet, music), and on
the server:

```bash
cd ~/gdr-docker && docker compose ps
docker compose logs auth-server warhammer-be | grep -i -E "migrations|error"
sudo certbot renew --dry-run
sudo reboot     # after the reboot: DNS updated, containers back up on their own
```

## Restoring a backup instead

To move an existing installation to a new server (or recover it), steps 1-7 are the same, except
the passwords and keys: use the old server's `.env`, `env/` and `certs/` (the backup of the
database contains the `gdr` user with its password). `.env` must have `GDR_DB_PASSWORD` too
(installations older than this setting don't): set it to the password in `env/*.env`
`DATABASE_URL`, since `create-db-user.sh` needs it on the empty folder. Before the first deploy restore the
`pg_dumpall` backup (the *Backup* command in the [production README](../README.md#on-the-server))
into the empty data folder. On the server, with the dump in `~/gdr.sql`:

```bash
cd ~/gdr-docker
docker compose up -d --wait postgres
docker compose exec -T postgres psql -U postgres -f - < ~/gdr.sql
rm ~/gdr.sql
```

`psql` reports that some roles and databases already exist: `create-db-user.sh` and
`create-databases.sh` created them on the empty folder and the dump creates them too; the data is restored anyway, and the dump
sets the `gdr` password again. The dump also contains each database's `drizzle.__drizzle_migrations`, so the
backends apply only the migrations newer than the dump. Never restore twice into the same data
folder: the rows would be duplicated.

> *To do*: there is no periodic backup of the database, `env/` and `certs/` yet, and this
> restore has not been tested as written.
