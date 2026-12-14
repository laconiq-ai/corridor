# Human takeover

LaconIQ Corridor can pause mutating actions on one session while a person uses the computer, then resume those actions when that person releases the session.

A takeover call writes a session lock and returns that record. The pause stays until a release for the same session. `expires_at` is null, so the 15-minute ticket window does not end it.

## Start a takeover

In a terminal:

```sh
corridor takeover --by ada --reason "Checking the dialog"
```

The session defaults to `default`. `--session <id>` or `-s <id>` selects another session. That flag is read wherever it appears on the command line, including `corridor --session work takeover`. `--by` (`-b`) is the operator name. When `--by` is omitted, the command stores `operator`. `--reason` (`-r`) is optional. When it is omitted, the stored reason is `Human operator initiated manual control.`

The help line names `--session` and `--by`. The parser also accepts `--reason` and `-r`.

The command prints a JSON envelope on standard output, with sorted keys. `ok` is true and `command` is `takeover`. `data` is the lock record. The process exits `0`.

From an MCP client, call `desktop_human_takeover`:

```json
{"action": "initiate", "operator_id": "ada", "reason": "Checking the dialog", "session_id": "default"}
```

`action` is required. The server treats `initiate` and `takeover` as the same action. The comparison is case-insensitive. `operator_id` may also be sent as `operatorId`. When both are omitted, the server stores `human_operator`. `reason` is optional and uses the same default sentence as the terminal command. `session_id` may also be sent as `sessionId`. When it is omitted, the session is `default`.

The tool result has `isError` false. The text inside it is JSON with `ok` true, `command` `human_takeover`, and `data` set to the lock record.

## The lock record

The record is a `SessionLockRecord`. After initiate, the JSON fields are:

- `session_id`: the session you named
- `control_state`: `human_takeover`
- `locked_by`: the operator id
- `locked_at`: Unix time in seconds
- `expires_at`: null
- `takeover_reason`: your reason, or the default sentence
- `takeover_at`: the same Unix time as `locked_at`
- `last_verified_checkpoint`: null

Initiate replaces any lock file already stored for that session and clears a checkpoint that was stored there.

The file is:

`$TMPDIR/laconiq-corridor-<uid>/session-lock-<sessionId>.json`

`<uid>` is the numeric user id of the process. When `TMPDIR` is unset, the directory is under `/tmp`. The write is atomic, then the file mode is `0600`. Session locator files live in that same directory. Ticket files live in the `approvals` folder beside it. See [Approval](approval.md).

## What stays paused

These calls check the session before they create a ticket and before they change the screen:

- `desktop_click` and `corridor click`
- `desktop_type` and `corridor type`
- `desktop_set_value` and `corridor set-value`
- `desktop_focus` and `corridor focus`
- `desktop_press` and `corridor press`

A retry that sends `approval_ticket` checks the session stored on that ticket before the ticket is consumed. The terminal flag is `--approval-ticket` (`-t`). A paused retry leaves the ticket unused.

`desktop_click`, `desktop_type`, `desktop_set_value`, and `desktop_focus` use `session_id` when you send it, and `default` when you do not. `desktop_press` has no `session_id` argument. On the MCP launch the press path checks session `default`. A takeover on another session leaves MCP press running. A takeover on `default` pauses it.

`corridor press` also has no session flag of its own. It uses the `--session` value on that command line, which defaults to `default`.

During the pause the code is `HUMAN_TAKEOVER_ACTIVE` and the terminal process exits `1`. Standard error gets `[ERROR] ServiceError HUMAN_TAKEOVER_ACTIVE`. Standard output is JSON with `ok` false, `error_code` `HUMAN_TAKEOVER_ACTIVE`, and `exit_code` `1`. The message is:

`HUMAN_TAKEOVER_ACTIVE: A person holds session '<sessionId>': <reason>. Mutating actions are paused. Next: run corridor release-takeover --session <sessionId>, then retry.`

On MCP the tool result has `isError` true. The payload includes `ok` false, `error_code` `HUMAN_TAKEOVER_ACTIVE`, and that same message.

A terminal `corridor press` of a blocked shortcut is refused first, with `DESTRUCTIVE_SHORTCUT_BLOCKED`, and that path does not consult the lock. On MCP, `desktop_press` consults the lock first, so a blocked shortcut during takeover returns `HUMAN_TAKEOVER_ACTIVE`. After release, that shortcut still returns `DESTRUCTIVE_SHORTCUT_BLOCKED`. The blocked list is in [Guardrails](guardrails.md).

## What keeps running

These calls run while a session is in `human_takeover`:

- `desktop_status`, `desktop_permissions`, `desktop_list_apps`, `desktop_list_windows`
- `desktop_snapshot`, `desktop_diff_snapshots`, `desktop_find_elements`, `desktop_verify_state`
- `desktop_get_ticket`, `desktop_reject_ticket`
- `corridor approve`, `corridor reject`
- `desktop_session_status`, `desktop_human_takeover`

A person can approve a ticket during the pause. The click, type, set-value, focus, or press that spends the ticket waits until release. The tool list is in [MCP tools](tools.md).

## Read the session

```sh
corridor session-status
```

```json
{"session_id": "default"}
```

`desktop_session_status` is read-only. The envelope command is `session-status` in the terminal and `session_status` from MCP. `--session` selects the session, and the MCP field is `session_id`.

When the lock file is missing, `control_state` is `available` and the holder fields are null. That read does not create a file.

`SessionControlState` also includes `agent_locked` and `suspended`. The `desktop_session_status` description names `available`, `agent_locked`, `human_takeover`, and `suspended`. A takeover command writes `human_takeover`. A release writes `available`. An `agent_locked` record whose `expires_at` is already past is reported as `available`, and that read leaves the file as it is. A `human_takeover` record has no expiry, so the same read leaves it in place.

## Release

```sh
corridor release-takeover --checkpoint "Dialog is closed"
```

`--session` selects the session and defaults to `default`. `--checkpoint` (`-c`) is optional. The help line names `--session`. The parser also accepts `--checkpoint` and `-c`.

From MCP:

```json
{"action": "release", "checkpoint": "Dialog is closed", "session_id": "default"}
```

`release` is case-insensitive. Any other `action` besides `initiate` and `takeover` fails with `INVALID_PARAMETER` and the reason `Action must be 'initiate' or 'release'`. A missing `action` fails with `MISSING_ARGUMENT` and the usage `'action' ('initiate' or 'release') is required`. Both of those are exit code `2` in the terminal.

Release writes this record for that session:

- `control_state` is `available`
- `locked_by`, `locked_at`, `expires_at`, `takeover_reason`, and `takeover_at` are null
- `last_verified_checkpoint` is the checkpoint string, or null when you omit it

Release writes `available` for that session, including when the session was already available. The terminal envelope uses `command` `release-takeover` and exits `0`. The MCP payload uses `command` `human_takeover` for both initiate and release.

The checkpoint is stored on the lock record and comes back from `session-status`. Click, type, set-value, press, and focus do not compare the screen with that string.

After release, the next mutating call follows the approval path. On the MCP launch that call returns `approval_required` until a person runs `corridor approve`. See [Approval](approval.md).

## One session at a time

Each session id has its own file, `session-lock-<sessionId>.json`. Takeover on `work` pauses click, type, set-value, and focus calls that use `work`. Calls that use `default` keep their own lock. MCP press follows session `default`, as described above.
