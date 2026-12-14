# Get ticket

LaconIQ Corridor reads one stored approval ticket and returns a redacted view. The terminal command is `corridor ticket <ticketId>`. The MCP tool is `desktop_get_ticket`. A tools/call named `get-ticket` or `get_ticket` is canonicalized to `desktop_get_ticket` before the read.

Both paths call `getTicket(ticketId:)` and encode the same `RedactedTicketResponse`. The registry marks `desktop_get_ticket` read-only. Its description says: "Read a ticket's id, action, ref, role, status, target digest, arguments digest, and expiry. Typed text and field values are not included." The encoded object also includes `created_at` and `instructions`.

The ticket file is `$TMPDIR/laconiq-corridor-<uid>/approvals/ticket-<ticketId>.json`. `<uid>` is the numeric user id of the process. When `TMPDIR` is unset, that directory is under `/tmp`.

## Returned fields

The object under `data` uses these keys. `created_at` and `expires_at` are JSON numbers, Unix seconds.

- `ticket_id` is the stored `ticketId`.
- `action` is the stored action string. Ticket creation writes `click`, `type`, `set-value`, `press`, or `focus`.
- `ref_id` is the ticket's `refId`.
- `role` is `locator.role`.
- `status` is the stored status raw value, with one rewrite described below.
- `target_digest` is the stored SHA-256 hex digest.
- `arguments_digest` is the stored SHA-256 hex digest. An empty argument map, and a stored ticket that has no `argumentsDigest` key, both produce `""`.
- `created_at` is the stored `createdAt`.
- `expires_at` is the stored `expiresAt`.
- `instructions` is built at read time. It is `A person runs 'corridor approve <ticketId>' in a terminal, then retries the same action with approval_ticket.` The id in that sentence is this ticket's id.

`target_digest` is SHA-256 of the locator canonical string `bundleId|windowId|path|role|subrole|identifier|titleHash`. A missing part is an empty string. `path` is `pathIndices` joined with `/`.

`arguments_digest` is SHA-256 of the argument pairs sorted by key, each `key=value`, joined with `&`.

Status values are `pending`, `approved`, `consumed`, `rejected`, `expired`, and `invalidated`.

When the stored status is `pending` and the current time is greater than `expiresAt`, the returned `status` is `expired`. The file on disk keeps `pending`. `getTicket` applies that rewrite only to the object it returns.

The terminal prints a pretty-printed JSON envelope with sorted keys: `ok` true, `command` `ticket`, `data` the object above, and `error` null. The process exits 0.

The MCP tool result has `isError` false. The text inside it is compact JSON with sorted keys: `ok` true, `command` `get_ticket`, and `data` the same object.

## Left out

These stored `ApprovalTicket` fields are absent from the response:

- `sessionId`
- `callerId`
- `spaceId`
- `approvedBy`
- `rejectedBy`
- `rejectionReason`
- `metadata`
- `locator`, except the `role` copied into the response

The locator fields left out are `refId`, `targetPid`, `bundleId`, `processStartTime`, `windowId`, `rootKind`, `pathIndices`, `subrole`, `identifier`, `titleHash`, `isSecure`, `createdAt`, and `expiresAt`. Creation copies `locator.refId` onto the ticket's `refId`, and that ticket field is what `ref_id` returns.

`metadata` holds the plaintext argument map. `createApprovalTicket` copies every argument pair into `metadata`. The store then adds `createdAtIso`, `createdPid`, and `sessionId`, and adds `callerId` and `spaceId` when those values were passed. The argument keys written for each action are:

- click: `refId`, `headed`
- type: `refId`, `text`, `clearExisting`
- set-value: `refId`, `value`
- focus: `refId`
- press: `combo`, `app`, `windowId`

`text` is the characters to type. `value` is the field value. `combo` is the key combination. Those strings stay in `metadata`. The response has `arguments_digest` for the map.

`ApprovalTicket` has no separate arguments field. The map exists as `argumentsDigest`, and again inside `metadata`.

`isExpired` is the check `current time > expiresAt`. It has no response key. It is the check that rewrites a pending ticket's returned status to `expired`.

## Calling it

```sh
corridor ticket <ticketId>
```

The terminal command takes that one positional id and no flag. Help describes it as "Read ticket status and digests. Typed text is omitted."

The MCP schema requires `ticket_id` (string) and sets `additionalProperties` to false. The handler also accepts `ticketId`.

A missing terminal id exits 2 with code `INVALID_ARGUMENTS` and message `Missing required argument: <ticketId>`.

A missing MCP id returns `isError` true, code `MISSING_ARGUMENT`, message `MISSING_ARGUMENT: Missing required argument 'ticket_id'. Usage: Parameter 'ticket_id' is required Next: pass that argument and retry.`

## When the read fails

`getTicket` returns nil when the ticket file is absent, and when `lstat` on that path fails.

The terminal then prints `ok` false, `code` and `error_code` `TICKET_NOT_FOUND`, message `Approval ticket '<ticketId>' not found.`, and exits 3.

The MCP tool result is `isError` true, code `TICKET_NOT_FOUND`, message `TICKET_NOT_FOUND: Approval ticket '<ticketId>' was not found. Next: check the id. If it expired, run the action again.`

These reads throw, and the terminal exit code follows the mapped service error:

- An empty id, an id longer than 64 characters, or an id containing a character other than a letter, digit, `-`, or `_` is `SERIALIZATION_ERROR`, exit 1. The reason is `Ticket ID cannot be empty.`, `Ticket ID exceeds maximum length of 64 characters.`, or `Path traversal or illegal characters detected in ticket ID: '<ticketId>'.`
- A ticket path that is a symbolic link is `STORAGE_PERMISSION_DENIED`, exit 4. The reason is `Ticket file is a symbolic link.`
- A ticket file whose owner uid differs from the process uid is `INSECURE_STORAGE`, exit 4. The reason is `UID mismatch: expected <process uid>, got <file uid>`.
- A file that does not decode as `ApprovalTicket` is `INTERNAL_ERROR`, exit 1.
