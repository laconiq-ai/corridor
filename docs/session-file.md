# Session files

LaconIQ Corridor keeps one session file and one session lock file for each session id. Both live in the directory from `CorridorIdentity.storageDirectoryURL`: `$TMPDIR/laconiq-corridor-<uid>`, or `/tmp/laconiq-corridor-<uid>` when `TMPDIR` is unset. `DesktopService` builds its `SessionLockManager` on the same directory as its `ReferenceStore`.

Times in both files are Unix seconds (`TimeInterval`, a JSON number).

## `session-<sessionId>.json`

`ReferenceStore.sessionFileURL` builds this path. `save` and `extendLocatorLifetime` call `validateSessionId` before they write. The id must be non-empty, at most 64 characters, and only letters, digits, `-`, and `_`. The CLI starts from session id `default` (`CLIRunner`, `--session` / `-s`). `DesktopServiceConfiguration.defaultSessionId` is `default`. MCP tools use `session_id` or `sessionId` when the caller passes one, and otherwise that default.

`writeSessionRecordAtomic` is the function that writes the bytes. It encodes a `SessionRecord` with `JSONEncoder` and `.sortedKeys`, replaces the file by rename, and leaves the mode at `0600`. The JSON names are the property names. A nil optional is left out.

### Fields

`SessionRecord`:

- `sessionId` (`String`): the session id in the file name
- `createdAt` (`Double`)
- `updatedAt` (`Double`)
- `expiresAt` (`Double`)
- `appPid` (`Int32?`)
- `bundleId` (`String?`)
- `locators` (`[String: ElementLocator]`): keyed by `refId`. The cap is `maxLocatorsPerSession` (default 500, clamped to 1...1000)

Each value in `locators` is an `ElementLocator`. The JSON names match the properties:

- `refId` (`String`)
- `targetPid` (`Int32`)
- `bundleId` (`String?`)
- `processStartTime` (`Double`)
- `windowId` (`String?`)
- `rootKind` (`String`): `application` or `window`
- `pathIndices` (`[Int]`)
- `role` (`String`)
- `subrole` (`String?`)
- `identifier` (`String?`)
- `titleHash` (`String?`)
- `isSecure` (`Bool`)
- `createdAt` (`Double`)
- `expiresAt` (`Double`)

### `ReferenceStore.save`

`DesktopService.snapshot` is the caller. It passes the captured locators, the active session id, `resolvedApp.pid`, and `resolvedApp.bundleId`.

These calls reach `snapshot`:

- `CLIRunner` for `snapshot`, `diff`, and `find`
- `MCPServerEngine` for `desktop_snapshot`, `desktop_diff_snapshots`, and `desktop_find_elements`

`save` writes one record:

- `sessionId` is the argument.
- `createdAt` stays the value from an unexpired file already on disk. A missing, unreadable, or expired file starts `createdAt` at the current time, and the previous locators are dropped.
- `updatedAt` is the current time.
- `expiresAt` is the current time plus `ReferenceStoreConfiguration.defaultTTL`. That default is `CorridorIdentity.expiryWindow`, 900 seconds.
- `appPid` and `bundleId` are the arguments when they are passed. Snapshot always passes both.
- `locators` merges the new locators onto the kept map by `refId`, drops expired locators, then drops the oldest locators by `createdAt` until the count is within `maxLocatorsPerSession`.

### `ReferenceStore.extendLocatorLifetime`

This rewrites the same file when the ref is already in it. It sets that locator's `expiresAt` to the later of its current value and `until`. When that time is later than the session `expiresAt`, the session `expiresAt` moves to match. `updatedAt` becomes the current time. The other fields stay.

A missing ref throws `locatorNotFound` and leaves the file unchanged.

Callers:

- `DesktopService.createApprovalTicket` calls it with `until` set to `ticket.locator.expiresAt`. `ApprovalStore.createTicket` has already set that locator expiry to the later of the original locator expiry and the ticket expiry (`now + defaultTTL`, 900 seconds unless the store was built with another TTL). `click`, `setValue`, `focus`, `type`, and `press` call `createApprovalTicket` when `requireApprovalForMutations` is true. The call is `try?`, so a missing ref leaves the session file as it was.
- `press` builds a synthetic locator (`@press:<pid>`) for the ticket. That ref is absent from the session file, so this call leaves the file unchanged.
- `CLIRunner` writes from the `type` command when the service is a `DesktopService` and approval is required. It calls `extendLocatorLifetime` with `until` set to `ticket.expiresAt`, then returns from `CLIRunner`.

`CLIRunner`, `main.swift`, and `MCPServer` set `requireApprovalForMutations` to true on the launches they build. `DesktopServiceConfiguration.default` leaves it false, and with that value `click`, `setValue`, `focus`, `type`, and `press` skip `extendLocatorLifetime`.

`executeTicket` leaves this file unchanged.

## `session-lock-<sessionId>.json`

`SessionLockManager.lockFile` builds this path. The lock methods write the session id into the file name as given.

`writeUnlocked` is the function that writes the bytes. It encodes a `SessionLockRecord` with a default `JSONEncoder` and then sets the mode to `0600`. `CodingKeys` use snake_case. A nil optional is left out.

### Fields

- `session_id` (`sessionId`, `String`)
- `control_state` (`controlState`): `available`, `agent_locked`, `human_takeover`, or `suspended`
- `locked_by` (`lockedBy`, `String?`)
- `locked_at` (`lockedAt`, `Double?`)
- `expires_at` (`expiresAt`, `Double?`)
- `takeover_reason` (`takeoverReason`, `String?`)
- `takeover_at` (`takeoverAt`, `Double?`)
- `last_verified_checkpoint` (`lastVerifiedCheckpoint`, `String?`)

The write methods set `available`, `agent_locked`, or `human_takeover`. `suspended` is on the enum, and none of these methods store it.

### `acquireLock`

Writes `control_state` `agent_locked`, `locked_by` as the agent id, `locked_at` as now, and `expires_at` as now plus the `ttl` argument or `defaultTTL`. `defaultTTL` is `CorridorIdentity.expiryWindow` (900 seconds) unless `SessionLockManager` was constructed with another value. `takeover_reason` and `takeover_at` are cleared. `last_verified_checkpoint` is copied from the file already on disk.

It throws, and leaves the file unchanged, when the current record is `human_takeover`, or when another agent holds an unexpired `agent_locked` record. `acquireLock` is only defined in `SessionLockManager`. No other source file calls it.

### `releaseLock`

Writes when the file is `agent_locked` and `locked_by` is that same agent. The new record is `control_state` `available`, with `last_verified_checkpoint` kept and the other optional fields cleared. A missing file returns `available` in memory. Any other current record is returned as read. `releaseLock` is only defined in `SessionLockManager`. No other source file calls it.

### `initiateTakeover`

Always writes. `control_state` is `human_takeover`. `locked_by` is the operator id. `locked_at` and `takeover_at` are now. `expires_at` is left unset, so the record stays until a release. `takeover_reason` is the reason argument, or `Human operator initiated manual control.` `last_verified_checkpoint` is cleared.

Callers:

- `DesktopService.initiateTakeover` forwards to the manager.
- `CLIRunner` command `takeover`. The operator is `--by` / `-b`, or `operator`. The reason is `--reason` / `-r`.
- `MCPServerEngine` tool `desktop_human_takeover` when `action` is `initiate` or `takeover`. The operator is `operator_id` or `operatorId`, or `human_operator`. The reason is `reason`.

### `releaseTakeover`

Always writes. `control_state` is `available`. `locked_by`, `locked_at`, `expires_at`, `takeover_reason`, and `takeover_at` are cleared. `last_verified_checkpoint` is the checkpoint argument.

Callers:

- `DesktopService.releaseTakeover` forwards to the manager.
- `CLIRunner` command `release-takeover`. The checkpoint is `--checkpoint` / `-c`.
- `MCPServerEngine` tool `desktop_human_takeover` when `action` is `release`. The checkpoint is `checkpoint`.

`getStatus`, the CLI command `session-status`, and the tool `desktop_session_status` read this file. An expired `agent_locked` record is reported as `available`. That read leaves the file as last written.
