# Hearth skills

Two portable skills teach an AI assistant how to work with a Hearth deployment:

| Skill | Teaches |
| --- | --- |
| [hearth-health-query](hearth-health-query/SKILL.md) | Answer health questions about a person from Hearth records through the MCP read tools. |
| [hearth-document-ingest](hearth-document-ingest/SKILL.md) | Upload medical PDFs and scans and submit extraction drafts for human review. |

Each skill is a folder with a `SKILL.md` (YAML front matter + instructions) and a `references/` folder, following the open Agent Skills format. The skills only describe how to call Hearth; they contain no data and no secrets.

## Install

**Claude Code** (plugin, includes both skills):

```bash
claude plugin marketplace add surekap/hearth
claude plugin install hearth@hearth
```

**Claude Code, manual copy:**

```bash
git clone https://github.com/surekap/hearth.git /tmp/hearth
cp -r /tmp/hearth/skills/hearth-* ~/.claude/skills/
```

**Claude.ai / Claude Desktop:** zip each skill folder and upload it under Settings → Capabilities → Skills.

**ChatGPT and other assistants:** paste the content of a `SKILL.md` (and its references) into the project or custom-GPT instructions.

The skills assume a Hearth MCP connection. See [AGENT_SETUP.md](../AGENT_SETUP.md) for how to deploy Hearth and connect an assistant.
