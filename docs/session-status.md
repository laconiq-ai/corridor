# Session status

LaconIQ Corridor reads the control state of one session with `corridor session-status` and with `desktop_session_status`. Both calls go through `DesktopService.getSessionControlStatus`, which returns `SessionLockManager.getStatus`. The call leaves that session's lock file as it found it.

## Terminal

```sh
corridor session-status
```

The session defaults to `default`. `--session <id>` or `-s <id>` selects another session. The flag is read wherever it appears on the command line, including `corridor --session work session-status`. `--session=<id>` and `-s=<id>` are the same flag. When it appears more than once, the last value is the session that is read.

The help line is `session-status [--session <id>]` and the text beside it is `Read the session control state and lock holder`.

A `--session` or `-s` with no value exits `2`. Standard error is `[ERROR] Missing value for option '--session'`. Standard output is JSON with `ok` false, `code` and `error_code` set to `INVALID_ARGUMENTS`, `message` and `error` set to `Missing value for option '--session'`, and `exit_code` and `exitCode` set to `2`.

On success the process exits `0` and prints one JSON envelope on standard output. Keys are sorted, and the JSON is pretty-printed. `ok` is true. `command` is `session-status`. `data` is the lock record. With no lock file for `default`, the envelope is:

```json
{
  "command" : "session-status",
  "data" : {
    "control_state" : "available",
    "session_id" : "default"
  },
  "ok" : true
}
```

Empty fields are left out of the JSON. In that report, `locked_by`, `locked_at`, `expires_at`, `takeover_reason`, `takeover_at`, and `last_verified_checkpoint` are absent.

The read opens the lock file and skips the accessibility driver. `--mock` and Accessibility trust leave the record unchanged.

## MCP

`desktop_session_status` is in `ToolRegistry.allTools`. `readOnlyHint` is true. `destructiveHint` is false. The description is `Read the session control state (available, agent_locked, human_takeover, or suspended) and the lock holder.`

The schema has one property, `session_id`, described as `Session identifier (default 'default').` Nothing is required. `additionalProperties` is false. The dispatch also accepts `sessionId`. When both are sent as strings, `session_id` is the one that is read. When both are omitted, the session is `default`. An explicit value is used as given.

```json
{"session_id": "default"}
```

A `tools/call` name of `desktop_session_status`, `session_status`, or `session-status` reaches this same read. The tool result has `isError` false. The text inside it is JSON with sorted keys: `ok` true, `command` `session_status`, and `data` set to the lock record.

When `LACONIQ_MCP_BROKER_CONTEXT` names an allowlist that omits this tool, the call returns `TOOL_NOT_ALLOWLISTED` and the lock file stays unread. On `corridor mcp`, a `tool.requested` audit event is written before the read. If that write fails, the result is `AUDIT_RECORDING_FAILED` and the lock file stays unread.

The tool list is in [MCP tools](tools.md).

## The record

`SessionLockRecord` encodes these fields:

- `session_id`
- `control_state`
- `locked_by`
- `locked_at` and `expires_at`, Unix time in seconds
- `takeover_reason`
- `takeover_at`, Unix time in seconds
- `last_verified_checkpoint`

`SessionControlState` has four values: `available`, `agent_locked`, `human_takeover`, and `suspended`.

A missing file is `available` for the session you asked about, and the other fields are absent. A file that already says `available` is returned as stored. After `corridor release-takeover` or a `desktop_human_takeover` release, that includes `last_verified_checkpoint` when a checkpoint was saved, and the holder fields are absent.

`human_takeover` is returned as stored. `corridor takeover` and `desktop_human_takeover` with action `initiate` or `takeover` write that state. The takeover write leaves `expires_at` unset, so the key is absent, and the 900-second `CorridorIdentity.expiryWindow` leaves the state in place. A file that already has a past `expires_at` is still returned as `human_takeover`. The expiry check runs only when the stored state is `agent_locked`. On the terminal the holder is `--by`, or `operator` when `--by` is omitted. On MCP the holder is `operator_id` or `operatorId`, or `human_operator` when both are omitted. The reason is the one you passed, or `Human operator initiated manual control.`

`agent_locked` is returned while `expires_at` is absent, or while the current time is still less than or equal to `expires_at`. `isExpired` is true when `expires_at` is set and the current Unix time is greater than that value. An expired `agent_locked` file is reported as a fresh `available` record: `session_id` is set, `control_state` is `available`, and the holder fields are absent. The file on disk stays the expired `agent_locked` record, and the next read reports `available` again.

`SessionLockManager.acquireLock` is the write that stores `agent_locked`, with `locked_by` set to the agent id and `expires_at` set to now plus a TTL. The default TTL is 900 seconds. `releaseLock` writes `available` when the stored state is `agent_locked` and `locked_by` matches the caller. Any other stored record is returned unchanged. No `corridor` command and no MCP tool calls either method. A status read reports `agent_locked` when a file already contains it.

`suspended` is a value the enum and the tool description both name. No command and no tool writes it. A file whose `control_state` is `suspended` is returned as stored, and the agent-lock expiry check leaves it in place.

## The lock file

The file for a session is:

`$TMPDIR/laconiq-corridor-<uid>/session-lock-<sessionId>.json`

`<uid>` is the numeric user id of the process. When `TMPDIR` is unset, the directory is under `/tmp`. `DesktopService` builds `SessionLockManager` on the reference store's `baseDirectory`, which is `CorridorIdentity.storageDirectoryURL`. Locator files for a session live in that same directory. The `approvals` directory sits beside the lock file.

Takeover, release, and `acquireLock` write the file atomically and then set its mode to `0600`. The status read opens the file that is already there. The session id is copied into `session-lock-<sessionId>.json` as given. `getStatus` does not call `ReferenceStore.validateSessionId`.

Building `DesktopService` creates the `approvals` directory when it is missing. The terminal command and the MCP launch both build that service before the read. The lock file appears when takeover, release, or `acquireLock` writes it.

A lock file that cannot be read or decoded exits `1`. Standard error is `[ERROR] Execution error INTERNAL_ERROR`. Standard output has `ok` false, `code` and `error_code` set to `INTERNAL_ERROR`, and `exit_code` `1`. The message is the system description followed by ` Next: retry the command.` The file stays in place. If `DesktopService` cannot start, standard error begins with `[ERROR] Failed to initialize DesktopService:`, standard output is `INTERNAL_ERROR` with the startup reason as the message, and the process exits `1` before the lock file is read.

## What `human_takeover` pauses

Click, type, set-value, focus, and press read this same record before they change the screen. The check stops them only when `control_state` is `human_takeover`. The code is `HUMAN_TAKEOVER_ACTIVE`, the terminal process exits `1`, and the message is:

`HUMAN_TAKEOVER_ACTIVE: A person holds session '<sessionId>': <reason>. Mutating actions are paused. Next: run corridor release-takeover --session <sessionId>, then retry.`

`<reason>` is `takeover_reason` from the record, or `Operator in manual control.` when that field is empty.

`available`, `agent_locked`, and `suspended` leave those five actions running. `corridor session-status` and `desktop_session_status` run in every state, including `human_takeover`.

Click, type, set-value, and focus check the session named on that call. `desktop_press` passes no session, so the MCP press path checks session `default`. `corridor press` also passes no session of its own. The service then uses the `--session` on that command line, which defaults to `default`. A takeover on `work` pauses terminal click, type, set-value, and focus for `work`. Terminal press checks `work` when that command line includes `--session work`. MCP press checks `default`.

A terminal `corridor press` of a blocked shortcut returns `DESTRUCTIVE_SHORTCUT_BLOCKED` before the lock is read. On MCP, `desktop_press` reads the lock first, so that shortcut during `human_takeover` returns `HUMAN_TAKEOVER_ACTIVE`. The blocked list is in [Guardrails](guardrails.md).
