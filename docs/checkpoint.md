# Last verified checkpoint

LaconIQ Corridor stores `lastVerifiedCheckpoint` on the session lock for one session. The property is a `String?` on `SessionLockRecord`. The JSON key is `last_verified_checkpoint`.

## The lock file

The file for a session is:

`$TMPDIR/laconiq-corridor-<uid>/session-lock-<sessionId>.json`

`<uid>` is the numeric user id of the process. When `TMPDIR` is unset, the directory is under `/tmp`. `DesktopService` builds `SessionLockManager` on the reference store directory, which is `CorridorIdentity.storageDirectoryURL`. A write encodes the whole record, replaces the file atomically, and sets the mode to `0600`. A nil value is left out of the JSON. A stored string appears as `last_verified_checkpoint`.

## Who writes it

`SessionLockManager.releaseTakeover(sessionId:checkpoint:)` stores the checkpoint string. It sets `lastVerifiedCheckpoint` to the `checkpoint` argument and writes `control_state` `available`. `locked_by`, `locked_at`, `expires_at`, `takeover_reason`, and `takeover_at` are nil on that record.

`DesktopService.releaseTakeover` passes the argument through.

In a terminal:

```sh
corridor release-takeover --checkpoint "Dialog is closed"
```

`--checkpoint` (`-c`) is the string. `--session` (`-s`) selects the session and defaults to `default`. The help line is `release-takeover [--session <id>]`. The parser also accepts `--checkpoint` and `-c`. Omitting the flag stores nil, and the saved JSON leaves `last_verified_checkpoint` out.

From an MCP client, `desktop_human_takeover` with `action` `release` reads `checkpoint` and passes it to the same method. The `action` comparison is case-insensitive. The tool property is `Optional state checkpoint on release.` `session_id` may also be sent as `sessionId`. When both are omitted, the session is `default`. A call named `human_takeover` or `human-takeover` reaches this tool through `canonicalizeToolName`.

`SessionLockManager.initiateTakeover` writes `lastVerifiedCheckpoint` as nil and replaces the lock file for that session. `DesktopService.initiateTakeover` calls it. The terminal command is `corridor takeover`. On MCP, `action` `initiate` or `takeover` takes this path, and a `checkpoint` argument on that action is left unused. The initiate write clears a checkpoint already stored for the session.

`SessionLockManager.acquireLock` copies `current?.lastVerifiedCheckpoint` onto the new `agent_locked` record. With no lock file, that copy is nil. `SessionLockManager.releaseLock` copies `cur.lastVerifiedCheckpoint` when the stored state is `agent_locked` and `locked_by` matches the agent id, then writes `control_state` `available`. No `corridor` command and no MCP tool calls `acquireLock` or `releaseLock`.

`getStatus` leaves the file as it is. A missing file comes back as a fresh `available` record with `lastVerifiedCheckpoint` nil. An `agent_locked` record whose `expires_at` is already past comes back the same way.

## Who reads it

`SessionLockManager.readUnlocked` decodes the lock file into `SessionLockRecord` and loads `lastVerifiedCheckpoint`. `getStatus` returns that decoded record when the file exists and the agent lock is still current. `DesktopService.getSessionControlStatus` returns `getStatus`.

```sh
corridor session-status
```

The command prints one JSON envelope on standard output. `ok` is true. `command` is `session-status`. `data` is the lock record. With a stored checkpoint, `data.last_verified_checkpoint` is that string. `--session` (`-s`) selects the session and defaults to `default`.

`desktop_session_status` returns the same record. The tool text has `ok` true, `command` `session_status`, and `data` set to the lock record. `session_id` or `sessionId` selects the session. When both are omitted, the session is `default`. A call named `session_status` or `session-status` reaches this read through `canonicalizeToolName`. The tool list is in [MCP tools](tools.md).

`corridor release-takeover` prints the record just written, so the envelope includes `last_verified_checkpoint` when a string was stored. A `desktop_human_takeover` release returns that same field inside `data`. `corridor takeover` and an initiate return the record with the field left out.

`acquireLock` reads the stored field and copies it onto the agent lock. `releaseLock` reads the stored field and copies it onto the released record.

Click, type, set-value, focus, and press call `assertSessionNotUnderTakeover`. That check reads `controlState` and `takeoverReason` from `getStatus`. The checkpoint string stays on the record for `session-status` and for the release response.

An expired `agent_locked` file keeps its previous `last_verified_checkpoint` on disk. The status read reports `available` and leaves that key off the returned record. The file stays in place until a later write replaces it.
