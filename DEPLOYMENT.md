# Deploying Hearth

Hearth runs as Docker Compose services on one Linux host:

- `app`: the Next.js production server on port 3000
- `postgres`: Postgres 17 with the named volume `hearth-postgres`
- `caddy` (optional, `docker-compose.proxy.yml`): automatic HTTPS

Uploaded documents are encrypted before they are written to `/app/storage`, which is bind-mounted from `HEARTH_STORAGE_DIR` on the host (default `./storage` next to the compose file).

## Option A: standalone VPS (recommended)

```bash
curl -fsSL https://raw.githubusercontent.com/surekap/hearth/main/deploy/install.sh \
  | sudo bash -s -- --domain hearth.example.com --email you@example.com --openai-key sk-...
```

[deploy/install.sh](deploy/install.sh) is idempotent. On a fresh host it installs Docker, clones the repository into `/opt/hearth`, writes `/opt/hearth/.env` with generated secrets, enables Caddy through `COMPOSE_FILE=docker-compose.yml:docker-compose.proxy.yml`, starts everything and waits for the app. On an existing install, `--update` fast-forwards the checkout and rebuilds. It never touches an existing `.env`, the database volume or the storage directory.

Requirements: a DNS A record for the domain pointing at the host, and ports 80 and 443 free. Without `--domain` the app listens on `127.0.0.1:3000` only; reach it through `ssh -L 3000:127.0.0.1:3000 root@host`, or pass `--expose-http` to listen on all interfaces over plain HTTP.

## Option B: behind an existing nginx-proxy

If the host already runs [nginx-proxy](https://github.com/nginx-proxy/nginx-proxy) with its ACME companion, use `docker-compose.production.yml` instead of the Caddy file. Put these in `.env`:

```dotenv
COMPOSE_FILE=docker-compose.yml:docker-compose.production.yml
VIRTUAL_HOST=hearth.example.com
LETSENCRYPT_HOST=hearth.example.com
LETSENCRYPT_EMAIL=you@example.com
PROXY_NETWORK=net
```

`PROXY_NETWORK` must be the external Docker network nginx-proxy listens on. To serve several hostnames, list them comma-separated in `VIRTUAL_HOST` and `LETSENCRYPT_HOST`. A server-local `docker-compose.override.yml` is Git-ignored and is loaded automatically by plain `docker compose` commands; keep host-specific proxy settings there if you prefer.

## The environment file

`install.sh` writes a complete `.env`. If you write it by hand, these are the keys that matter (see the README for the full table):

```dotenv
COMPOSE_FILE=docker-compose.yml:docker-compose.proxy.yml
AUTH_TRUST_HOST=true
AUTH_URL=https://hearth.example.com
NEXTAUTH_URL=https://hearth.example.com
NEXT_PUBLIC_APP_URL=https://hearth.example.com
HEARTH_APP_URL=https://hearth.example.com
HEARTH_DOMAIN=hearth.example.com
LETSENCRYPT_EMAIL=you@example.com

POSTGRES_DB=hearth
POSTGRES_USER=hearth
POSTGRES_PASSWORD=<openssl rand -base64 32>
POSTGRES_BIND_ADDRESS=127.0.0.1

AUTH_SECRET=<openssl rand -base64 32>
DOCUMENT_ENCRYPTION_KEY=<openssl rand -hex 32>
CRON_SECRET=<openssl rand -base64 32>

HEARTH_STORAGE_DIR=/opt/hearth/storage
APP_BIND_ADDRESS=127.0.0.1
APP_PORT=3000

SEED_USER_EMAIL=you@example.com
SEED_USER_PASSWORD=<strong password>
SEED_USER_NAME=Your name

EXTRACTION_PROVIDER=openai
OPENAI_API_KEY=sk-...
```

`NEXT_PUBLIC_APP_URL` is baked into the image at build time. Rebuild after changing it. Keep `DOCUMENT_ENCRYPTION_KEY` in a password manager; losing it makes every stored document unreadable.

## Releasing an update

```bash
sudo /opt/hearth/deploy/install.sh --update
```

Or by hand, with a database dump first when the release changes the schema:

```bash
cd /opt/hearth
install -d -m 0700 backups
docker compose exec -T postgres sh -lc 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc' \
  > "backups/hearth-$(date +%Y%m%d-%H%M%S).dump"

test -z "$(git status --porcelain --untracked-files=no)" || { echo "dirty checkout"; exit 1; }
git fetch origin main && git merge --ff-only origin/main
docker compose config --quiet
docker compose build --pull app
docker compose up -d
```

The app container waits for Postgres, applies the Drizzle schema, runs idempotent backfills and the seed, then starts `next start`. Postgres and the storage directory are not recreated.

## Verify

```bash
cd /opt/hearth
docker compose ps
docker compose logs --tail=200 app
curl -fsS http://127.0.0.1:3000/login >/dev/null && echo app ok
curl -fsS https://hearth.example.com/login >/dev/null && echo https ok
```

Sign in and open an existing document. That exercises the database, the encryption key and the storage mount together.

## Routine operations

```bash
docker compose logs -f app
docker compose restart app
du -sh /opt/hearth/storage
docker compose exec -T postgres sh -lc \
  'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "select pg_size_pretty(pg_database_size(current_database()));"'
```

Mint or rotate an API token for MCP clients and scripted uploads:

```bash
sudo /opt/hearth/deploy/mint-token.sh [user e-mail] [--rotate]
```

## Backups

A recoverable backup has three parts:

1. a Postgres dump (command above),
2. the complete storage directory,
3. the exact `DOCUMENT_ENCRYPTION_KEY`, stored separately.

Copy dumps off the host. Snapshot or sync the storage directory with an independent tool. Test a restore now and then; files without the database, or either without the key, are useless.

## Rollback

Application rollback is code-only: check out the last good commit, rebuild `app`, `docker compose up -d`. Never delete the Postgres volume or the storage directory. If the failed release changed the schema incompatibly, stop the app, restore the pre-release dump, then start the older image. `docker/start.sh` only applies forward schema state.

## Postgres over a tailnet with TLS (optional)

Health Bridge clients that need publicly trusted TLS can connect to Postgres over Tailscale using the host's MagicDNS name. The certificate and key are generated on the host only.

```bash
cd /opt/hearth
sudo ./ops/hetzner/install-postgres-tls.sh <machine>.<tailnet>.ts.net
# then in .env:
#   POSTGRES_BIND_ADDRESS=<tailscale ip>
#   POSTGRES_SSL=on
#   POSTGRES_TLS_DIR=/var/lib/hearth/postgres-tls
#   HEALTH_BRIDGE_DATABASE_HOST=<machine>.<tailnet>.ts.net
docker compose up -d postgres
```

A systemd timer renews the certificate when fewer than 30 days remain:

```bash
systemctl status hearth-postgres-tls.timer
openssl s_client -starttls postgres -connect <tailscale ip>:5432 -servername <machine>.<tailnet>.ts.net </dev/null
```

## Troubleshooting

- `app` never becomes healthy: `docker compose logs app`. Usually a database connection, schema or missing-secret problem.
- Uploads fail with filesystem errors: check `HEARTH_STORAGE_DIR` exists and is writable, and that an external mount is actually mounted (`findmnt`).
- HTTPS returns 502 or a certificate error: `docker compose logs caddy`; check DNS and that 80/443 are reachable.
- Existing documents cannot open after a deployment: stop and verify `DOCUMENT_ENCRYPTION_KEY`. Do not generate a new one.
- Generated links show localhost: set all four URL variables and rebuild the image.
