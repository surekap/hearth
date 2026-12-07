# Hearth: setup runbook for AI assistants

This file is written for an AI assistant (Claude, ChatGPT, or any agent that can run shell commands) that a person has asked to set up Hearth. Follow it in order. A human can follow it too.

Hearth is a self-hosted family health record. It runs in Docker on one Linux server. Assistants talk to it through MCP (Model Context Protocol) tools and two skills.

## Rules for the assistant

- Ask the person for each input in step 1 before you run anything on their server.
- Show each command before you run it on their server. Run it only after they agree.
- Do not print the `DOCUMENT_ENCRYPTION_KEY` or the database password into the chat. Tell the person where the file is.
- The API token is a secret. Use it in configuration files and commands; do not repeat it in prose.
- Never run commands that delete the Docker volume `hearth-postgres` or the storage directory.

## 1. Collect inputs

| Input | Required | Notes |
| --- | --- | --- |
| SSH access to a Linux VPS | yes | Ubuntu or Debian is simplest. 1 vCPU, 2 GB RAM, 20 GB disk is enough. Root or sudo. |
| Domain name pointed at the server | recommended | An A record such as `hearth.example.com`. Enables automatic HTTPS. Without it the app stays on localhost and needs an SSH tunnel. |
| Contact e-mail | with a domain | Used for the Let's Encrypt certificate. |
| OpenAI API key | optional | Enables real PDF extraction and AI answers. Without it Hearth uses a mock extractor. |
| First login e-mail and name | optional | Defaults: `admin@<domain>` and `Admin`. The password is generated. |

## 2. Deploy on the server

Run on the server as root (replace the values):

```bash
curl -fsSL https://raw.githubusercontent.com/surekap/hearth/main/deploy/install.sh \
  | sudo bash -s -- --domain hearth.example.com --email you@example.com --openai-key sk-...
```

Without a domain:

```bash
curl -fsSL https://raw.githubusercontent.com/surekap/hearth/main/deploy/install.sh | sudo bash -s --
```

The script installs Docker if needed, clones the repository into `/opt/hearth`, writes `/opt/hearth/.env` with generated secrets, starts Postgres, the app and (with a domain) Caddy for HTTPS, waits until the app answers, and prints the URL and login. It takes three to six minutes. Run it again with `--update` to upgrade later.

If it fails, read the last 80 lines it printed. The usual causes are: port 80/443 already used by another web server, the DNS record not pointing at this server yet, or too little RAM for the build.

## 3. Check the first login

Open the printed URL. Sign in with the printed e-mail and password. The Profiles page shows one profile named after the first user. Add other family members there. Note each profile's id from its page URL; ingestion needs it.

Advise the person to copy `/opt/hearth/.env` to a password manager now. The encryption key in it cannot be recovered.

## 4. Mint an API token

On the server:

```bash
sudo /opt/hearth/deploy/mint-token.sh
```

It prints one line starting with `hearth_`. That token authenticates the MCP connection and scripted uploads. Rotate it later with `--rotate`.

## 5. Connect the assistant to Hearth (MCP)

Pick the row that matches the assistant you are setting up.

| Assistant | Connection | Tools you get |
| --- | --- | --- |
| Claude Code | remote HTTP with bearer header | read tools (health questions) |
| Claude Code | stdio over SSH | read tools + ingest tools |
| Claude Desktop | stdio over SSH | read tools + ingest tools |
| claude.ai (web), ChatGPT | remote HTTP with OAuth | read tools; needs an OAuth provider, see `docs/mcp-health.md` |
| Other MCP clients that allow custom headers | remote HTTP with bearer header | read tools |

**Claude Code, read tools over HTTPS:**

```bash
claude mcp add --transport http hearth https://hearth.example.com/api/mcp \
  --header "Authorization: Bearer hearth_..."
```

**Claude Code or Claude Desktop, all tools through SSH** (the server runs the MCP process inside the app container; nothing is installed locally):

```bash
claude mcp add hearth -- ssh root@hearth.example.com \
  "cd /opt/hearth && docker compose exec -T -e HEARTH_API_TOKEN=hearth_... app ./node_modules/.bin/tsx scripts/hearth-mcp.ts"
```

For Claude Desktop put the same command in `claude_desktop_config.json` (Settings → Developer → Edit Config):

```json
{
  "mcpServers": {
    "hearth": {
      "command": "ssh",
      "args": [
        "root@hearth.example.com",
        "cd /opt/hearth && docker compose exec -T -e HEARTH_API_TOKEN=hearth_... app ./node_modules/.bin/tsx scripts/hearth-mcp.ts"
      ]
    }
  }
}
```

SSH key authentication must already work from the person's machine to the server without a password prompt. Files for the ingest tools go in `/opt/hearth/ingest` on the server (for example with `scp`); inside the container that folder is `/app/ingest`.

**claude.ai and ChatGPT** cannot send a bearer header. They need the OAuth setup described in `docs/mcp-health.md` (an external identity provider with token introspection). Tell the person this is a separate, longer task, and offer the Claude Code or Claude Desktop route first.

## 6. Install the skills

The skills teach the assistant how to use the tools well. Install the ones for the assistant you are configuring.

**Claude Code:**

```bash
claude plugin marketplace add surekap/hearth
claude plugin install hearth@hearth
```

**Claude.ai / Claude Desktop:** download the repository, zip `skills/hearth-health-query` and `skills/hearth-document-ingest`, and upload them under Settings → Capabilities → Skills.

**ChatGPT:** create a Project (or custom GPT) and paste the content of `skills/hearth-health-query/SKILL.md` and `skills/hearth-document-ingest/SKILL.md` into its instructions.

## 7. Verify

1. Ask the assistant: "Use Hearth to list my profiles." It must call `hearth_list_profiles` and return the profile names.
2. Upload the sample report to the first profile, then ask "What is my latest ALT?":

```bash
curl -fsS -X POST https://hearth.example.com/api/documents/upload \
  -H "Authorization: Bearer hearth_..." \
  -F "file=@fixtures/apollo-sample-lab-report.pdf" -F "profileId=<profile id>" -F "documentType=lab_report"
```

Open the review URL, confirm the drafts, then ask the question again. The answer must cite the value from the sample (ALT 67 U/L, flagged high).

## 8. Keep it running

- Update: `sudo /opt/hearth/deploy/install.sh --update`
- Logs: `cd /opt/hearth && docker compose logs -f app`
- Backup: a Postgres dump + the storage directory + the encryption key. See `DEPLOYMENT.md`.

## 9. Troubleshooting

| Symptom | Check |
| --- | --- |
| `claude mcp list` shows hearth as failed | Run the ssh command by hand. It must print `Hearth health MCP server running on stdio.` on stderr and then wait. |
| 401 from `/api/mcp` or upload | Token was rotated or mistyped. Mint again. |
| Certificate errors on the domain | DNS not yet pointing at the server, or ports 80/443 blocked. `docker compose logs caddy`. |
| Extraction stays `pending` | No `OPENAI_API_KEY` in `.env`, or the key is invalid. `docker compose logs app`. |
| Upload returns 409 | The same file already exists for that profile. Use the returned document id. |
