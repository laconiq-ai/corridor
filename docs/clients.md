# AI app setup

Corridor works with Claude Desktop, Claude Code, OpenAI Codex, Cursor, Gemini CLI and Antigravity. Each app starts `laconiq-corridor` on your Mac and talks to it over standard input and output. Nothing leaves your Mac.

## Set up every app at once

```bash
corridor up --workspace ~/Projects/my-app
```

`corridor up` backs up each config it changes (into `~/.laconiq/corridor/backups`), adds an entry named `laconiq-corridor`, keeps your other MCP servers, and sets a 24-hour folder rule for the workspace. It skips a config it cannot read or back up and tells you which one. Restart each AI app afterward.

To pick apps, or to see the plan without writing anything:

```bash
corridor setup-agents --client claude --client cursor --use-grants --dry-run
```

Drop `--dry-run` to apply it. `--client` takes `gemini`, `antigravity`, `claude`, `claude-code`, `codex`, `cursor` or `all`. `--replace-desktop-commander` also removes old `desktop-commander` entries.

## Where each app keeps its config

- **Claude Desktop:** `~/Library/Application Support/Claude/claude_desktop_config.json`
- **Claude Code:** `~/.claude.json`
- **OpenAI Codex:** `~/.codex/config.toml`
- **Cursor:** `~/.cursor/mcp.json`
- **Gemini CLI:** `~/.gemini/settings.json`
- **Antigravity:** `~/.gemini/antigravity/mcp_config.json`

## Add it by hand

For a JSON config, add this under `mcpServers`, with the path to your binary:

```json
"laconiq-corridor": {
  "command": "/path/to/laconiq-corridor",
  "args": ["--profile", "commander", "--use-grants", "mcp"]
}
```

Leave out `--profile commander --use-grants` to offer only the 17 screen and app tools. For Codex, add the same command and args as a `[mcp_servers.laconiq-corridor]` table.

## How approvals work

- **Reading:** tools that only read (`fs_read`, `fs_list`, `fs_search`, `desktop_snapshot` and the like) run without asking.
- **Changes:** clicks, typing, file writes and commands wait for a single-use approval ticket unless you start Corridor with `--auto-approve-scoped`, which approves file writes and sandboxed commands inside your allowed folders only.
- **Always blocked:** secret files (`.env`, `.ssh`, `.aws`, keys and the like), privilege commands such as `sudo`, and file deletion.

See [approval.md](approval.md) and [guardrails.md](guardrails.md) for the details.
