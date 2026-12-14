# Expiry

LaconIQ Corridor stores `expiresAt` as Unix time in seconds. `CorridorIdentity.expiryWindow` is `900` (15 minutes). A ticket, a locator, and a lock are past that time when the current time is greater than `expiresAt`. The instant equal to `expiresAt` is still inside the window.

## Ticket

`ApprovalStore.createTicket` takes `now` from `Date().timeIntervalSince1970`. It stores `createdAt` as that `now` and `expiresAt` as `now + defaultTTL`.

The store sets `defaultTTL` with `max(0, defaultTTL)`. The initializer default is `CorridorIdentity.expiryWindow`, which is `900`. `DesktopService` constructs `ApprovalStore()` with that default, so a ticket file has `expiresAt` equal to `createdAt` plus `900`.

The locator copied onto the ticket is `locator.withExpiresAt(max(locator.expiresAt, ticketExpiresAt))`. That copy lasts until the later of the locator deadline and the ticket deadline.

The file is `$TMPDIR/laconiq-corridor-<uid>/approvals/ticket-<ticketId>.json`. The key in the file is `expiresAt`. `<uid>` is the numeric user id of the process. When `TMPDIR` is unset, the directory is under `/tmp`.

## Locator

A snapshot builds an `ElementLocator` and omits `expiresAt`. The initializer default is the current Unix time plus `CorridorIdentity.expiryWindow`, so the field is construction time plus `900`.

`ReferenceStore.save` writes each locator with the `expiresAt` already on it. The session record's own `expiresAt` is the save time plus the store `defaultTTL`. The configuration sets that TTL with `max(0, defaultTTL)`, and the default is `900`. `DesktopService` uses `ReferenceStore()`, so a save sets the session deadline to the save time plus `900`. A locator kept in that save keeps its own `expiresAt`.

Creating a ticket calls `extendLocatorLifetime(refId:sessionId:until:)` with the ticket's `expiresAt`. The stored locator's `expiresAt` becomes `max(existing.expiresAt, until)`. When that value is later than the session record's `expiresAt`, the session record's `expiresAt` moves to the same value. The call uses `try?`. A press target is a synthetic locator and is absent from the session file, so the session file stays as it was.

The session file is `$TMPDIR/laconiq-corridor-<uid>/session-<sessionId>.json`. The session record and each locator use the key `expiresAt`.

## Lock

`SessionLockManager.acquireLock` takes `now` from `Date().timeIntervalSince1970`. It stores `lockedAt` as `now` and `expiresAt` as `now + effectiveTTL`. `effectiveTTL` is the `ttl` argument when the caller passes one, and `defaultTTL` otherwise. The manager's default `defaultTTL` is `CorridorIdentity.expiryWindow` (`900`). `DesktopService` constructs `SessionLockManager(baseDirectory:)` with that default, so an acquired lock has `expiresAt` equal to `lockedAt` plus `900`. The `corridor` commands and the MCP tools leave `acquireLock` unused.

`initiateTakeover` stores `expiresAt` as nil. `isExpired` is false when `expiresAt` is nil, so a human takeover stays until release. `releaseLock`, when `locked_by` matches the caller, and `releaseTakeover` write `expiresAt` as nil.

The lock file is `$TMPDIR/laconiq-corridor-<uid>/session-lock-<sessionId>.json`. The JSON key is `expires_at`.

## What a read returns

After that time, while the file still holds the original record, a read reports the deadline as elapsed and leaves the file in place.

### Ticket

`corridor ticket <ticketId>` and `desktop_get_ticket` call `getTicket`. While the file status is still `pending` and the current time is greater than `expiresAt`, the returned `status` is `expired`. The returned `expires_at` is the stored `expiresAt`. The file keeps status `pending`.

The terminal prints an envelope with `ok` true and `command` `ticket`, and the process exits `0`. The MCP tool result has `isError` false. Its text has `ok` true, `command` `get_ticket`, and the same `data`. The object still includes `instructions`, built at read time: `A person runs 'corridor approve <ticketId>' in a terminal, then retries the same action with approval_ticket.`

`listTickets` returns the status stored in the file, so that same file lists as `pending`.

`corridor approve` on that pending file writes status `expired` and fails with exit `5`. `code` and `error_code` are `TICKET_EXPIRED`. The message is `TICKET_EXPIRED: Approval ticket '<ticketId>' expired at <expiresAt>. Tickets last 15 minutes, the same window as element locators. Next: run the action again, then approve the new ticket.`

### Locator

`getLocator` is the read. When the session record is still inside its own `expiresAt` and the locator's `expiresAt` is past, the read throws `locatorExpired`. The session file stays, and that locator stays in `locators`.

Click, set-value, focus, and type resolve the ref through this read. On the terminal the process exits `3`. `code` and `error_code` are `LOCATOR_EXPIRED`. `message` and `error` are:

`LOCATOR_EXPIRED: Locator '<refId>' expired at <expiresAt>. Locators last 15 minutes, the same window as approval tickets. Next: capture a fresh snapshot, then retry.`

`<expiresAt>` is the locator's stored deadline. On MCP the tool result has `isError` true. The text has `ok` false, `error.code` and `error_code` set to `LOCATOR_EXPIRED`, and `error.message` and `message` set to that same string.

When the session record's own `expiresAt` is past, the load removes the session file and fails with `SESSION_EXPIRED`.

`corridor verify` resolves the ref with `try?`. An expired locator, while the session file is still present, is reported as missing. With expected role and expected value both omitted, `outcome` is `confirmed`, `verified_state.status` is `absent`, and `message` is `Target element '<refId>' confirmed absent from session.` When either expected role or expected value is set, `outcome` is `not_completed`, `verified_state.status` is `locator_not_found`, and `message` is `Target locator '<refId>' not found in session '<sessionId>'.` The session file stays.

### Lock

`corridor session-status` and `desktop_session_status` call `getStatus`. When the file's `control_state` is `agent_locked` and the current time is greater than `expires_at`, the returned record has `session_id` set and `control_state` `available`. `locked_by`, `locked_at`, `expires_at`, `takeover_reason`, `takeover_at`, and `last_verified_checkpoint` are absent. That JSON is the same shape as a session with no lock file. The file on disk stays `agent_locked` with its original `expires_at`.

The terminal envelope has `ok` true and `command` `session-status`, and the process exits `0`. The MCP text has `ok` true and `command` `session_status`.

A stored `human_takeover` is returned as written. The expiry check runs when the stored state is `agent_locked`. When `expires_at` is absent, `isExpired` is false, and a stored `agent_locked` record is returned as written.
