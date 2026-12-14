# Uninstall

Follow these steps in order. Step 2 uses backups that step 5 deletes.

## 1. Stop the dashboard

```sh
corridor down
```

`corridor down` stops the Local Permissions Dashboard that `corridor up` started and removes its `dashboard.pid` file. Quit **LaconIQ Corridor.app** if it is open.

## 2. Remove the MCP entries that `corridor up` wrote

`corridor up` (and the app's **Configure AI Clients** button) adds a server entry named `laconiq-corridor` to each detected AI app's config. Other entries in these files are left as they were.

| AI app | Config file | Entry to delete |
| --- | --- | --- |
| Claude Desktop | `~/Library/Application Support/Claude/claude_desktop_config.json` | `mcpServers` > `laconiq-corridor` |
| Claude Code | `~/.claude.json` | `mcpServers` > `laconiq-corridor` |
| Cursor | `~/.cursor/mcp.json` | `mcpServers` > `laconiq-corridor` |
| Gemini CLI | `~/.gemini/settings.json` | `mcpServers` > `laconiq-corridor` |
| Antigravity | `~/.gemini/antigravity/mcp_config.json` | `mcpServers` > `laconiq-corridor` |
| OpenAI Codex | `~/.codex/config.toml` | the `[mcp_servers."laconiq-corridor"]` table |

Delete the entry in each file, save, and restart that AI app.

Before it changes a config file that already has content, `corridor up` saves a copy as `~/.laconiq/corridor/backups/<client>-<unix-time>.bak`. If that copy cannot be written, or the config cannot be read, `corridor up` leaves the config unchanged and lists the app under `skippedClients` with the code `ERR_CONFIG_BACKUP_FAILED`. A config that is not valid JSON (or, for Codex, not readable TOML) is also left unchanged and listed with `ERR_CONFIG_PARSE_FAILED`; one that cannot be written (for example a read-only folder) is listed with `ERR_CONFIG_WRITE_FAILED`. The other apps are still configured, and the command still exits 0 even if every app was skipped. A config path that is a symbolic link is never followed or replaced; that app is listed with `ERR_CONFIG_SYMLINK_SKIPPED`, and you add or remove its entry by hand. Copying a backup over the config also undoes any change made to that file after the backup, so deleting the entry by hand is usually safer.

## 3. Remove the command and the dashboard files

```sh
rm -f "$HOME/.local/bin/corridor" "$HOME/.local/bin/laconiq-corridor"
rm -rf "$HOME/.local/share/corridor-web"
```

`corridor` is the symlink and `laconiq-corridor` is the binary. `~/.local/share/corridor-web` holds the Local Permissions Dashboard files.

## 4. Remove the app

Move **LaconIQ Corridor.app** from **Applications** to the Trash. If the app added `~/.local/bin` to your `PATH`, `~/.zprofile` has these two lines, which you can delete:

```sh
# Added by LaconIQ Corridor Setup
export PATH="$HOME/.local/bin:$PATH"
```

## 5. Remove Corridor state

```sh
rm -rf "$HOME/.laconiq/corridor"
rm -rf "${TMPDIR:-/tmp}/laconiq-corridor-$(id -u)"
```

- `~/.laconiq/corridor` holds workspace grants, opt-in setup notes, the config backups from step 2, and the dashboard log.
- `$TMPDIR/laconiq-corridor-<uid>` holds approval tickets, session and lock files, the audit log.

After this step an empty `~/.laconiq` folder may remain. It is safe to delete with `rmdir "$HOME/.laconiq"` if nothing else uses it.

## Your workspace folder is kept

When you do not pass `--workspace`, `corridor up` creates `~/Projects/my-app` as your workspace. It is your folder, not Corridor state, so uninstalling leaves it and anything you saved in it in place on purpose. Delete it only if you want to.

## 6. Optional: Accessibility permission

To remove the Accessibility permission, open **System Settings > Privacy & Security > Accessibility** and remove **LaconIQ Corridor** (or the Terminal app you granted).

## If you used the setup scripts from a source checkout

