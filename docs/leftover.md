# Leftover files

People read **LaconIQ Corridor**.

[`scripts/uninstall.sh`](../scripts/uninstall.sh) removes `~/.local/bin/laconiq-corridor` and `~/.local/bin/corridor` only; see [Uninstall](uninstall.md) and [Paths](paths.md). It does not remove any other binary in `~/.local/bin`, `~/.local/share/corridor-web`, the MCP entries in AI-app configuration files, the persistent state in `~/.laconiq/corridor`, optional broker or kill-switch files, or the runtime state directory under `TMPDIR`. [Uninstall](uninstall.md) lists the full steps.

## Runtime directory under `TMPDIR`

`CorridorIdentity.storageDirectoryURL(uid:)` in [`Sources/LaconiqCore/CorridorIdentity.swift`](../Sources/LaconiqCore/CorridorIdentity.swift) reads `TMPDIR` from the process environment (falling back to `/tmp` when `TMPDIR` is unset) and appends `laconiq-corridor-<uid>`, where `<uid>` is the numeric user id from `getuid()`. See [Temporary directory](tmpdir.md).

```text
$TMPDIR/laconiq-corridor-<uid>/
  approvals/
    ticket-<ticketId>.json
  session-<sessionId>.json
  session-lock-<sessionId>.json
  audit.jsonl
  kill_switch
```

Directories created by the stores use mode `0700`, and regular files inside them use mode `0600`, owned by `<uid>`:

| Path under `laconiq-corridor-<uid>/` | Writer | When it is created |
| --- | --- | --- |
| `approvals/ticket-<ticketId>.json` | [`ApprovalStore`](../Sources/LaconiqCore/Persistence/ApprovalStore.swift) | A mutating CLI command or MCP tool pauses for approval and calls `createTicket` (note that `ApprovalStore.init` inside `DesktopService.init` creates the empty `approvals/` directory on startup). |
| `session-<sessionId>.json` | [`ReferenceStore`](../Sources/LaconiqCore/Persistence/ReferenceStore.swift) | `snapshot`, `diff`, `find`, `desktop_snapshot`, `desktop_diff_snapshots`, or `desktop_find_elements` saves captured locators. |
| `session-lock-<sessionId>.json` | [`SessionLockManager`](../Sources/LaconiqCore/Governance/SessionLockManager.swift) | `takeover`, `release-takeover`, or `desktop_human_takeover` writes a lock record (`acquireLock` and `releaseLock` write the same path if called). |
| `audit.jsonl` | [`AuditEmitter`](../Sources/LaconiqCore/Governance/AuditEmitter.swift) | `AuditEmitter.init` on `corridor mcp` / `corridor --mcp` ensures the parent directory exists, and `emit` opens `audit.jsonl` with `O_CREAT | O_APPEND` on the first MCP `tools/call`. |
| `kill_switch` | [`KillSwitchController`](../Sources/LaconiqCore/Governance/KillSwitchController.swift) | Default `killFilePath` when `LACONIQ_KILL_SWITCH_FILE` is unset; written only if `createKillFile()` is called (no CLI command or MCP tool calls `createKillFile()`). |

## Why runtime files remain on disk

- **Approval tickets (`approvals/ticket-<ticketId>.json`):** `approveTicket`, `rejectTicket`, `consumeTicket`, and `invalidateTicket` rewrite the existing JSON file in place with the updated status (`approved`, `rejected`, `consumed`, `expired`, or `invalidated`) and never unlink it. `ApprovalStore.purgeExpiredTickets()` removes `ticket-*.json` files whose `expiresAt` is earlier than `now`, and nothing in this tree calls `purgeExpiredTickets()`; see [purgeExpiredTickets](purge.md).
- **Session locator files (`session-<sessionId>.json`):** `ReferenceStore.save` removes expired locators and evicts older entries past `maxLocatorsPerSession` inside the JSON map, then writes the updated `SessionRecord` back to `session-<sessionId>.json` (see [Session files](session-file.md)). A session file is unlinked automatically only when `loadSessionUnlocked` reads an expired session (`record.isExpired`) or when `readSessionRecord` encounters unreadable JSON. `deleteSession`, `sweepExpiredSessions`, and `clearAllSessions` are defined on `ReferenceStore` and have no callers in this tree.
- **Session lock files (`session-lock-<sessionId>.json`):** `releaseTakeover` and `releaseLock` delete the file when the released record carries no checkpoint, and otherwise keep it with `control_state` set to `"available"` (see [Session lock record](lock-record.md)). Leftover lock files whose holder is gone or expired are also swept. `getStatus` reports an expired `agent_locked` record as `available` in memory.
- **Audit log (`audit.jsonl`):** `AuditEmitter.emit` appends newline-delimited JSON events and never truncates or deletes `audit.jsonl` (see [Audit line](audit-line.md)).
- **Atomic staging files (`*.tmp.<uuid>`):** `ApprovalStore.createTicket`, `ReferenceStore.writeSessionRecordAtomic`, and `BrokerContext.writeContextFile` stage writes in `<target>.tmp.<uuid>` and `rename` them over the target file, calling `unlink` on the temp file if writing or renaming fails.

## Other files outside `scripts/uninstall.sh`

- **Client MCP configurations:** `corridor up`, `corridor setup-agents` and the app's **Configure AI Clients** button write a `laconiq-corridor` entry (and, for remote setup, `laconiq-corridor-remote`) into Claude Desktop, Claude Code, Cursor, Gemini CLI, Antigravity and Codex configuration files (see [Clients](clients.md)). An operator may also add entries by hand. `scripts/install.sh` and `scripts/uninstall.sh` do not edit these files. `corridor up` saves a backup of each config file that already had content in `~/.laconiq/corridor/backups/<client>-<unix-time>.bak`, and leaves a config unchanged (reported under `skippedClients` as `ERR_CONFIG_BACKUP_FAILED`) when that backup cannot be written; [Uninstall](uninstall.md) shows which entry to delete in each file.
- **Persistent state (`~/.laconiq/corridor`):** workspace grants, opt-in setup notes, config backups, and the dashboard `dashboard.log` and `dashboard.pid` files.
- **Dashboard files (`~/.local/share/corridor-web`):** installed by the app or copied from the release archive.
- **Optional external governance files:** Any file referenced by `LACONIQ_MCP_BROKER_CONTEXT` (see [Broker context file](broker-file.md)) or `LACONIQ_KILL_SWITCH_FILE` (see [Broker kill switch](kill-switch.md)) lives at the caller-supplied path and is never removed by LaconIQ Corridor.

## Removing leftover runtime state

After stopping any running `laconiq-corridor mcp` process, remove the per-user temporary directory from a terminal:

```sh
rm -rf "${TMPDIR:-/tmp}/laconiq-corridor-$(id -u)"
```

The next command or MCP launch recreates `laconiq-corridor-<uid>/` and `approvals/` as needed.
