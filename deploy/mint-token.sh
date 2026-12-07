#!/usr/bin/env bash
# Print a Hearth API token for MCP clients and scripted uploads.
#
#   sudo /opt/hearth/deploy/mint-token.sh                 # token of the seeded admin user
#   sudo /opt/hearth/deploy/mint-token.sh you@example.com # token of another user
#   sudo /opt/hearth/deploy/mint-token.sh you@example.com --rotate
#
# An existing token is reused unless --rotate is given. Rotating invalidates
# every client that still uses the old token.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/.."
EMAIL="${1:-}"
[ $# -gt 0 ] && shift
exec docker compose exec -T app ./node_modules/.bin/tsx scripts/mint-api-token.ts ${EMAIL:+--email="$EMAIL"} "$@"
