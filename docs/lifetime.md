# Locator lifetime

LaconIQ Corridor keeps each element locator for 900 seconds, the same window as an approval ticket. That window is `expiryWindow` in `CorridorIdentity`.

## When a locator is created

A snapshot builds one `ElementLocator` for each element it walks.

On macOS the snapshot id is `s<pid>_<low 16 bits of the Unix time>_<counter>`. The ref is `@<snapshotId>:e<n>`. The mock driver uses `s<index>` in that same ref shape. Those constructors leave `createdAt` and `expiresAt` to the initializer. `createdAt` is the current Unix time. `expiresAt` is that time plus 900 seconds.

`snapshot` writes the locators into `$TMPDIR/laconiq-corridor-<uid>/session-<sessionId>.json`. The default session id is `default`. When `TMPDIR` is unset, the directory is under `/tmp`. The session's `expiresAt` is the time of that save plus the reference store's default TTL, 900 seconds. Locators already past their own `expiresAt` are left out of the file. The file keeps at most 500 locators and drops the ones with the oldest `createdAt` past that cap.

A press that needs approval builds a synthetic locator with ref `@press:<pid>` and the same default expiry, and stores that locator on the ticket.

A locator is expired when the current time is greater than `expiresAt`. Resolving it then raises `locatorExpired`. The message says locators last 15 minutes, the same window as approval tickets. A session file past its own `expiresAt` raises `sessionExpired` on load, and that load deletes the file.

## When createApprovalTicket extends it

`click`, `setValue`, `focus`, `type`, and `press` call `createApprovalTicket` when the action requires approval.

The function stores the ticket first. The ticket's `expiresAt` is the current time plus 900 seconds. The locator copied onto the ticket takes the later of its current `expiresAt` and the ticket's `expiresAt`.

`createApprovalTicket` then calls `extendLocatorLifetime` with `until` set to the ticket's `expiresAt`. The session locator's `expiresAt` becomes the later of the value already stored and that ticket time. `createdAt` stays. When the new time is later than the session file's `expiresAt`, the session file takes that time too, so the file still loads for the retry after approve. A lookup that fails is ignored, and the ticket stays. The press ref was saved on the ticket only, so the session lookup finds nothing.

The terminal `type` command, when approval is required and the service is `DesktopService`, stores the ticket and calls `extendLocatorLifetime` with the ticket's `expiresAt`.

## The shared 900 seconds

`expiryWindow` is 900. The locator initializer, a new session record, the reference store's default TTL, a new ticket (`createdAt` plus 900 seconds when the caller passes no expiry), and the approval store's default TTL all use it. `isExpired` on a locator and on a ticket is the current time greater than `expiresAt`.
