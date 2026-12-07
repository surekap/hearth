# Hearth — self-hosted family health record

Hearth keeps a family's medical history in one private place that you run yourself. Upload lab reports, prescriptions, scans and discharge summaries per family member. An LLM extracts the values into drafts, you confirm them, and Hearth turns them into trends, timelines, exports and source-linked answers. AI assistants (Claude, ChatGPT, anything that speaks MCP) can query the record and ingest documents through a small set of tools.

- **Private by design.** Documents are AES-256-GCM encrypted at rest. Every query is scoped to one profile. Drafts never become records until a person confirms them.
- **One server, one command.** Docker Compose on any Linux VPS, with automatic HTTPS.
- **Works offline.** Without an OpenAI key, a deterministic mock extractor keeps the whole flow usable.

## Set it up with your AI assistant

Paste this into Claude Code, ChatGPT (with a shell-capable agent) or any assistant that can run commands:

```text
Read https://raw.githubusercontent.com/surekap/hearth/main/AGENT_SETUP.md and follow it step by step. Deploy Hearth on my VPS, then connect yourself to it over MCP and install the Hearth skills. Ask me for the server, domain, e-mail and API key before you run anything, and show me each server command first.
```

[AGENT_SETUP.md](AGENT_SETUP.md) is the runbook the assistant follows. It is also a fine checklist for a human.

## Set it up by hand

On a fresh Ubuntu or Debian VPS with a DNS record pointing at it:

```bash
curl -fsSL https://raw.githubusercontent.com/surekap/hearth/main/deploy/install.sh \
  | sudo bash -s -- --domain hearth.example.com --email you@example.com --openai-key sk-...
```

In three to six minutes it prints a URL and a login. The script installs Docker if needed, clones this repository into `/opt/hearth`, writes `.env` with generated secrets, starts Postgres, the app and Caddy (HTTPS), and waits for the app to come up. Re-run with `--update` to upgrade. Run `deploy/install.sh --help` for all options, including an install without a domain.

Back up `/opt/hearth/.env` straight away. It holds `DOCUMENT_ENCRYPTION_KEY`; without it every stored document is unreadable.

Already have a reverse proxy, or want the details? See [DEPLOYMENT.md](DEPLOYMENT.md).

## Connect an AI assistant

Hearth exposes MCP tools. Read tools (`hearth_list_profiles`, `hearth_get_health_records`, `hearth_get_family_history`) are available over HTTPS at `/api/mcp` with a bearer token. Ingest tools (scan, upload, submit extraction drafts) run over stdio, inside the app container.

```bash
sudo /opt/hearth/deploy/mint-token.sh                      # prints hearth_...

# Claude Code, read tools over HTTPS
claude mcp add --transport http hearth https://hearth.example.com/api/mcp \
  --header "Authorization: Bearer hearth_..."

# Claude Code or Claude Desktop, all tools through SSH (nothing to install locally)
claude mcp add hearth -- ssh root@hearth.example.com \
  "cd /opt/hearth && docker compose exec -T -e HEARTH_API_TOKEN=hearth_... app ./node_modules/.bin/tsx scripts/hearth-mcp.ts"
```

claude.ai and ChatGPT connect over OAuth instead of a header; that needs an identity provider and is described in [docs/mcp-health.md](docs/mcp-health.md). Local-folder ingestion is described in [docs/mcp-prescription-ingest.md](docs/mcp-prescription-ingest.md).

### Skills

Two portable skills in [skills/](skills/README.md) teach an assistant how to use those tools well:

- **hearth-health-query**: answer questions about a person's labs, diagnoses, reports, medications, wearables, genetics and family history, with citations and caveats.
- **hearth-document-ingest**: upload PDFs and scans, or extract them yourself and submit review drafts, without ever confirming data on the user's behalf.

```bash
claude plugin marketplace add surekap/hearth
claude plugin install hearth@hearth
```

For claude.ai, upload the skill folders under Settings → Capabilities → Skills. For ChatGPT, paste the `SKILL.md` files into a Project's instructions.

## What is inside

- **Next.js 16** (App Router), TypeScript, Tailwind 4, shadcn/ui, Recharts
- **Postgres 17** through Drizzle ORM
- **Auth.js v5** e-mail/password sign-in with JWT sessions
- **Extraction**: OpenAI Responses API with a strict JSON schema when `OPENAI_API_KEY` is set; a mock provider otherwise
- **AI answers**: exact latest-value lookups are computed locally; interpretive questions go to a reasoning model with source-linked evidence. See [docs/chat-implementation.md](docs/chat-implementation.md).
- **Export**: doctor-friendly PDF, raw JSON and a FHIR bundle per profile
- **Health Bridge**: wearables and phones write into a private Postgres schema per profile; Hearth keeps every source row and builds daily rollups.
- **iPhone uploads**: an iOS Shortcut can POST to `/api/documents/upload` with the bearer token

### Guarantees the code enforces

- **Profile isolation.** Every clinical query filters by `profile_id`; every API route calls `requireProfile`; the AI context is selected before anything reaches a model.
- **Drafts are never trusted.** Extraction writes `extracted_items`. Dashboards and AI read `status = 'confirmed'` only.
- **Storage never sees plaintext.** Files are encrypted before `putObject`; the only decryption path is the authenticated, audit-logged file endpoint.
- **Audit trail.** Uploads, views, extractions, accepts, rejects and AI questions land in `audit_logs`; the exact AI context packet lands in `ai_context_logs`.

## Local development

Prerequisites: Node 22+, a local Postgres.

```bash
npm install
cp .env.example .env.local      # then edit DATABASE_URL and generate the secrets
npm run db:push                 # create tables
npm run db:seed                 # observation types + first user
npm run dev                     # http://localhost:3000
```

Sign in with `SEED_USER_EMAIL` / `SEED_USER_PASSWORD` from `.env.local` (defaults `admin@hearth.local` / `hearth-dev`). A sample lab report for the upload flow is at `fixtures/apollo-sample-lab-report.pdf`.

```bash
npm test          # vitest
npm run lint
npx tsc --noEmit
```

## Environment variables

| Variable | Purpose |
| --- | --- |
| `DATABASE_URL` | Postgres connection string (Compose builds it from `POSTGRES_*`) |
| `AUTH_SECRET` | Auth.js JWT secret (`openssl rand -base64 32`) |
| `DOCUMENT_ENCRYPTION_KEY` | 32-byte hex key for AES-256-GCM (`openssl rand -hex 32`). Back it up. |
| `CRON_SECRET` | Bearer secret for the extraction-queue recovery endpoint |
| `NEXT_PUBLIC_APP_URL`, `AUTH_URL`, `NEXTAUTH_URL`, `HEARTH_APP_URL` | Public URL of the app. Baked into the image at build time. |
| `OPENAI_API_KEY` | Enables real extraction and AI answers |
| `EXTRACTION_PROVIDER` | `openai` or `mock` |
| `EXTRACTION_MODEL`, `REASONING_MODEL`, `UTILITY_MODEL`, `OPENAI_MODEL` | Model overrides; blank uses the defaults |
| `DOCUMENT_STORAGE_DIR` | Encrypted document path inside the app (`/app/storage` in Docker) |
| `HEARTH_STORAGE_DIR` | Host directory mounted at `/app/storage` (Compose) |
| `HEARTH_INGEST_DIR` | Host directory mounted read-only at `/app/ingest` for MCP ingestion (Compose) |
| `HEARTH_DOMAIN`, `LETSENCRYPT_EMAIL` | Hostname and contact for Caddy (`docker-compose.proxy.yml`) |
| `SEED_USER_EMAIL`, `SEED_USER_PASSWORD`, `SEED_USER_NAME` | First user, created on first start |
| `HEALTH_BRIDGE_DATABASE_HOST`, `_PORT`, `_NAME`, `_SSLMODE`, `HEALTH_BRIDGE_TIMEZONE` | Connection details shown to Health Bridge clients and the local-day boundary for rollups |
| `HEARTH_MCP_OAUTH_*` | Optional OAuth resource-server settings for remote clients, see [docs/mcp-health.md](docs/mcp-health.md) |
| `HEARTH_API_TOKEN`, `HEARTH_INGEST_ROOTS` | Used by the stdio MCP process, not by the web app |

## Key directories

```
deploy/            install.sh (VPS bootstrap/update), mint-token.sh, Caddyfile
skills/            portable AI skills (health query, document ingest)
scripts/           hearth-mcp.ts (stdio MCP server), mint-api-token.ts, imports
src/db/            schema and seed
src/lib/           auth, crypto, storage, extraction, ai, mcp, health-bridge
src/app/api/       upload, process, review, observations, ai, export, mcp
src/app/(app)/     timeline, dashboard, metrics, documents, review, upload, ask, profiles, export
docs/              MCP setup, Health Bridge, chat implementation, validation notes
```

## Roadmap

From [SPEC.md](SPEC.md): native iOS shell with Share Extension and HealthKit sync, then Android share intent and Health Connect.
