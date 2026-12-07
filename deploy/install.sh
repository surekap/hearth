#!/usr/bin/env bash
# Hearth installer and updater for a Linux VPS.
#
# Fresh server (Debian/Ubuntu, or any distro that already has Docker + git):
#
#   curl -fsSL https://raw.githubusercontent.com/surekap/hearth/main/deploy/install.sh \
#     | sudo bash -s -- --domain hearth.example.com --email you@example.com --openai-key sk-...
#
# Update a server installed this way:
#
#   sudo /opt/hearth/deploy/install.sh --update
#
# What it does: installs Docker if missing, clones or fast-forwards the repo in
# /opt/hearth, writes a .env with freshly generated secrets on first run, starts
# Postgres + the app (+ Caddy for HTTPS when --domain is given), waits until the
# app is healthy and prints the login details. It never overwrites an existing
# .env and never deletes the database volume or the document storage directory.
set -euo pipefail

REPO_URL="${HEARTH_REPO_URL:-https://github.com/surekap/hearth.git}"
BRANCH="${HEARTH_BRANCH:-main}"
INSTALL_DIR="${HEARTH_INSTALL_DIR:-/opt/hearth}"
DOMAIN=""
EMAIL=""
OPENAI_KEY=""
ADMIN_EMAIL=""
ADMIN_PASSWORD=""
ADMIN_NAME="Admin"
STORAGE_DIR=""
EXPOSE_HTTP=0
UPDATE_ONLY=0

usage() {
  sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
  cat <<USAGE

Options:
  --domain <host>        Public hostname pointing at this server. Enables automatic HTTPS (Caddy).
  --email <address>      Contact e-mail for Let's Encrypt. Required with --domain.
  --openai-key <key>     OpenAI API key. Enables real PDF extraction and AI answers (otherwise mock).
  --admin-email <addr>   First login e-mail (default: admin@<domain> or admin@hearth.local).
  --admin-password <pw>  First login password (default: generated).
  --admin-name <name>    Display name of the first profile (default: Admin).
  --dir <path>           Install directory (default: /opt/hearth).
  --branch <name>        Git branch to deploy (default: main).
  --storage-dir <path>   Where encrypted documents live (default: <dir>/storage).
  --expose-http          Without --domain: listen on 0.0.0.0:3000 instead of 127.0.0.1 (plain HTTP, no TLS).
  --update               Only pull the latest code and rebuild. Skips .env creation.
  -h, --help             Show this help.
USAGE
}

die() { echo "error: $*" >&2; exit 1; }
log() { printf '\n==> %s\n' "$*"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --domain) DOMAIN="$2"; shift 2 ;;
    --email) EMAIL="$2"; shift 2 ;;
    --openai-key) OPENAI_KEY="$2"; shift 2 ;;
    --admin-email) ADMIN_EMAIL="$2"; shift 2 ;;
    --admin-password) ADMIN_PASSWORD="$2"; shift 2 ;;
    --admin-name) ADMIN_NAME="$2"; shift 2 ;;
    --dir) INSTALL_DIR="$2"; shift 2 ;;
    --branch) BRANCH="$2"; shift 2 ;;
    --storage-dir) STORAGE_DIR="$2"; shift 2 ;;
    --expose-http) EXPOSE_HTTP=1; shift ;;
    --update) UPDATE_ONLY=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown option: $1 (see --help)" ;;
  esac
done

[ "$(id -u)" -eq 0 ] || die "run as root: sudo bash install.sh ..."
if [ -n "$DOMAIN" ] && [ -z "$EMAIL" ]; then die "--email is required with --domain (Let's Encrypt contact)"; fi
case "$DOMAIN" in *://*|*/*) die "--domain takes a bare hostname such as hearth.example.com" ;; esac

rand_b64() { if command -v openssl >/dev/null 2>&1; then openssl rand -base64 32; else head -c 32 /dev/urandom | base64 | tr -d '\n'; fi; }
rand_hex32() { if command -v openssl >/dev/null 2>&1; then openssl rand -hex 32; else od -An -tx1 -N32 /dev/urandom | tr -d ' \n'; fi; }
rand_pw() { head -c 24 /dev/urandom | base64 | tr -d '/+=\n' | cut -c1-20; }

# ---------------------------------------------------------------- prerequisites
log "Checking prerequisites"
if command -v apt-get >/dev/null 2>&1; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq
  apt-get install -y -qq ca-certificates curl git >/dev/null
fi
command -v git >/dev/null 2>&1 || die "git is required; install it and re-run"
command -v curl >/dev/null 2>&1 || die "curl is required; install it and re-run"

if ! command -v docker >/dev/null 2>&1; then
  log "Installing Docker Engine (get.docker.com)"
  curl -fsSL https://get.docker.com | sh
fi
docker compose version >/dev/null 2>&1 || die "the 'docker compose' plugin is missing; install docker-compose-plugin and re-run"
systemctl enable --now docker >/dev/null 2>&1 || true

# ---------------------------------------------------------------- code
if [ -d "$INSTALL_DIR/.git" ]; then
  log "Updating checkout in $INSTALL_DIR"
  git -C "$INSTALL_DIR" fetch --quiet origin "$BRANCH"
  if [ -n "$(git -C "$INSTALL_DIR" status --porcelain --untracked-files=no)" ]; then
    die "$INSTALL_DIR has local modifications; commit, stash or discard them before updating"
  fi
  git -C "$INSTALL_DIR" checkout --quiet "$BRANCH"
  git -C "$INSTALL_DIR" merge --ff-only --quiet "origin/$BRANCH"
else
  [ "$UPDATE_ONLY" -eq 0 ] || die "--update given but $INSTALL_DIR is not a Hearth checkout"
  log "Cloning $REPO_URL ($BRANCH) into $INSTALL_DIR"
  git clone --quiet --branch "$BRANCH" "$REPO_URL" "$INSTALL_DIR"
fi
cd "$INSTALL_DIR"
echo "Deploying $(git rev-parse --short HEAD): $(git log -1 --pretty=%s)"

# ---------------------------------------------------------------- environment
ENV_FILE="$INSTALL_DIR/.env"
if [ -f "$ENV_FILE" ]; then
  log "Keeping existing $ENV_FILE"
  if [ -n "$DOMAIN$OPENAI_KEY$ADMIN_EMAIL$ADMIN_PASSWORD$STORAGE_DIR" ] && [ "$UPDATE_ONLY" -eq 0 ]; then
    echo "note: .env already exists, so --domain/--openai-key/--admin-*/--storage-dir were ignored. Edit $ENV_FILE and re-run with --update."
  fi
else
  [ "$UPDATE_ONLY" -eq 0 ] || die "--update given but $ENV_FILE does not exist"
  log "Writing $ENV_FILE with generated secrets"
  STORAGE_DIR="${STORAGE_DIR:-$INSTALL_DIR/storage}"
  if [ -n "$DOMAIN" ]; then
    APP_URL="https://$DOMAIN"
    COMPOSE_FILES="docker-compose.yml:docker-compose.proxy.yml"
    BIND="127.0.0.1"
    ADMIN_EMAIL="${ADMIN_EMAIL:-admin@$DOMAIN}"
  else
    PUBLIC_IP="$(curl -fsS --max-time 5 https://api.ipify.org 2>/dev/null || hostname -I 2>/dev/null | awk '{print $1}')"
    if [ "$EXPOSE_HTTP" -eq 1 ]; then BIND="0.0.0.0"; APP_URL="http://${PUBLIC_IP:-localhost}:3000"; else BIND="127.0.0.1"; APP_URL="http://localhost:3000"; fi
    COMPOSE_FILES="docker-compose.yml"
    ADMIN_EMAIL="${ADMIN_EMAIL:-admin@hearth.local}"
  fi
  ADMIN_PASSWORD="${ADMIN_PASSWORD:-$(rand_pw)}"
  if [ -n "$OPENAI_KEY" ]; then PROVIDER="openai"; else PROVIDER="mock"; fi

  umask 077
  cat > "$ENV_FILE" <<ENV
# Generated by deploy/install.sh on $(date -u +%Y-%m-%dT%H:%M:%SZ). Keep this file private.
COMPOSE_FILE=$COMPOSE_FILES

# Public URL (baked into the image at build time: re-run install.sh after changing it)
AUTH_TRUST_HOST=true
AUTH_URL=$APP_URL
NEXTAUTH_URL=$APP_URL
NEXT_PUBLIC_APP_URL=$APP_URL
HEARTH_APP_URL=$APP_URL
HEARTH_DOMAIN=$DOMAIN
LETSENCRYPT_EMAIL=$EMAIL

# Network binding
APP_BIND_ADDRESS=$BIND
APP_PORT=3000
POSTGRES_BIND_ADDRESS=127.0.0.1
POSTGRES_PORT=5432

# Database
POSTGRES_DB=hearth
POSTGRES_USER=hearth
POSTGRES_PASSWORD=$(rand_b64 | tr -d '/+=')

# Secrets. DOCUMENT_ENCRYPTION_KEY encrypts every uploaded document: back it up
# somewhere other than this server. Losing it makes all documents unreadable.
AUTH_SECRET=$(rand_b64)
DOCUMENT_ENCRYPTION_KEY=$(rand_hex32)
CRON_SECRET=$(rand_b64)

# Encrypted document storage on the host
HEARTH_STORAGE_DIR=$STORAGE_DIR

# First login (created on first start if the user does not exist)
SEED_USER_EMAIL=$ADMIN_EMAIL
SEED_USER_PASSWORD=$ADMIN_PASSWORD
SEED_USER_NAME=$ADMIN_NAME

# AI extraction and Q&A. mock = offline deterministic provider.
EXTRACTION_PROVIDER=$PROVIDER
OPENAI_API_KEY=$OPENAI_KEY
OPENAI_MODEL=
EXTRACTION_MODEL=
REASONING_MODEL=
UTILITY_MODEL=

# Health Bridge: hostname shown to profiles that connect a watch/phone bridge
HEALTH_BRIDGE_DATABASE_HOST=${DOMAIN:-localhost}
HEALTH_BRIDGE_DATABASE_SSLMODE=verify-full

# Remote MCP over OAuth (optional, see docs/mcp-health.md)
HEARTH_MCP_OAUTH_ISSUER=
HEARTH_MCP_OAUTH_INTROSPECTION_URL=
HEARTH_MCP_OAUTH_CLIENT_ID=
HEARTH_MCP_OAUTH_CLIENT_SECRET=
HEARTH_MCP_OAUTH_SUBJECTS=
ENV
  umask 022

  KEY_BACKUP="/root/hearth-document-encryption-key.txt"
  if [ ! -e "$KEY_BACKUP" ]; then
    (umask 077; grep '^DOCUMENT_ENCRYPTION_KEY=' "$ENV_FILE" > "$KEY_BACKUP")
  fi
fi

# shellcheck disable=SC1090
set -a; . "$ENV_FILE"; set +a
STORAGE_DIR="${HEARTH_STORAGE_DIR:-$INSTALL_DIR/storage}"
install -d -m 0750 "$STORAGE_DIR"

if [ -n "${HEARTH_DOMAIN:-}" ] && command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q '^Status: active'; then
  log "Opening ports 80 and 443 in ufw"
  ufw allow 80/tcp >/dev/null; ufw allow 443/tcp >/dev/null
fi

# ---------------------------------------------------------------- start
log "Building and starting containers (first build takes a few minutes)"
docker compose config --quiet
docker compose up -d --build --remove-orphans

log "Waiting for the app to become healthy"
for _ in $(seq 1 120); do
  if curl -fsS --max-time 3 "http://127.0.0.1:${APP_PORT:-3000}/login" >/dev/null 2>&1; then HEALTHY=1; break; fi
  sleep 3
done
if [ "${HEALTHY:-0}" -ne 1 ]; then
  docker compose ps
  docker compose logs --tail=80 app
  die "the app did not answer on port ${APP_PORT:-3000} within 6 minutes; see the logs above"
fi

# ---------------------------------------------------------------- summary
cat <<SUMMARY

Hearth is running.

  URL:            ${NEXT_PUBLIC_APP_URL}
  Login e-mail:   ${SEED_USER_EMAIL}
  Login password: ${SEED_USER_PASSWORD}   (also in ${ENV_FILE})
  Install dir:    ${INSTALL_DIR}
  Documents:      ${STORAGE_DIR} (encrypted at rest)
  Extraction:     ${EXTRACTION_PROVIDER}$( [ "${EXTRACTION_PROVIDER}" = mock ] && printf ' (set OPENAI_API_KEY in .env and re-run with --update for real extraction)')

Next steps
  * Back up ${ENV_FILE} (or at least DOCUMENT_ENCRYPTION_KEY) off this server now.
  * Mint an API token for MCP clients and scripted uploads:
      sudo ${INSTALL_DIR}/deploy/mint-token.sh
  * Update later with:
      sudo ${INSTALL_DIR}/deploy/install.sh --update
  * Logs: cd ${INSTALL_DIR} && docker compose logs -f app
SUMMARY
if [ -z "${HEARTH_DOMAIN:-}" ] && [ "${APP_BIND_ADDRESS:-127.0.0.1}" = "127.0.0.1" ]; then
  cat <<TUNNEL
  * No domain was given, so the app only listens on localhost. Reach it from your machine with:
      ssh -L 3000:127.0.0.1:3000 root@<server-ip>    then open http://localhost:3000
    Re-run with --domain to get public HTTPS, or --expose-http for plain HTTP on port 3000.
TUNNEL
fi
