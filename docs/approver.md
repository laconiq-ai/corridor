# Approver

LaconIQ Corridor stores the approving name on `approvedBy` and the rejecting name on `rejectedBy`. `corridor ticket` and `desktop_get_ticket` return a redacted view of the ticket file. Both names stay on the file.

## Where `approvedBy` is written

`corridor approve` calls `approveTicket(ticketId:approvedBy:)`. The call runs when the stored status is `pending` and the current time is less than or equal to `expiresAt`. It takes an exclusive lock on the ticket file and rewrites that file in place.

The file is:

`$TMPDIR/laconiq-corridor-<uid>/approvals/ticket-<ticketId>.json`

`<uid>` is the numeric user id of the process. When `TMPDIR` is unset, the directory is under `/tmp`.

The terminal flag is `--by` (`-b`), including `--by=<name>`. Omit `--by` and the command passes `cli_operator`.

A name string is written in two places:

- the top-level key `approvedBy`
- `metadata.approvedBy`

Both values are JSON strings, and they hold the same name. The file encoder sorts keys and writes one compact object. A nil name leaves both keys absent. An empty string is stored as `""`.

The same write sets `metadata.approvedAt` to the current time in seconds since 1970, as a string, and sets `status` to `approved`.

A pending ticket past `expiresAt` is stored as `expired` on that attempt. `approvedBy` and `metadata.approvedBy` stay as they were, which on a new ticket is absent. The call then fails.

`desktop_approve_ticket` throws `unsupportedOperation` before any store write. The reason is `This server cannot approve its own tickets. Next: a person runs corridor approve <ticketId>, then retries with approval_ticket.` That tool leaves `approvedBy` unwritten.

Create leaves `approvedBy` absent. Reject, consume, and invalidate copy the stored `approvedBy` onto the rewritten ticket.

## Where `rejectedBy` is written

`corridor reject` and `desktop_reject_ticket` call `rejectTicket(ticketId:rejectedBy:reason:)`. The call runs when the stored status is `pending`. It takes an exclusive lock on the ticket file and rewrites that file in place. A pending ticket past `expiresAt` can still be stored as `rejected`.

The file is the same `ticket-<ticketId>.json` under `$TMPDIR/laconiq-corridor-<uid>/approvals`.

The terminal flag is `--by` (`-b`), including `--by=<name>`. Omit `--by` and the command passes `cli_operator`.

The MCP handler reads `rejected_by` when that argument is a string, and otherwise `rejectedBy`. Omit both and the name passed to the store is nil. This tool has no `cli_operator` default.

A name string is written in two places:

- the top-level key `rejectedBy`
- `metadata.rejectedBy`

Both values are JSON strings, and they hold the same name. A nil name leaves both keys absent. An empty string is stored as `""`.

The same write sets `metadata.rejectedAt` to the current time in seconds since 1970, as a string, and sets `status` to `rejected`. A passed reason is stored on `rejectionReason` and `metadata.rejectionReason`.

Create leaves `rejectedBy` absent. Approve, consume, and invalidate copy the stored `rejectedBy` onto the rewritten ticket.

## What the ticket reads return

`corridor ticket <ticketId>` and `desktop_get_ticket` both call `getTicket(ticketId:)`. A tools/call named `get-ticket` or `get_ticket` is canonicalized to `desktop_get_ticket` before the read.

`getTicket` decodes the file, so the ticket in memory includes `approvedBy` when the file has that key, and `rejectedBy` when the file has that key. Each handler then builds a `RedactedTicketResponse`. The encoded `data` object has these keys:

- `ticket_id`
- `action`
- `ref_id`
- `role`
- `status`
- `target_digest`
- `arguments_digest`
- `created_at`
- `expires_at`
- `instructions`

`approvedBy` has no key in this object. `rejectedBy` has no key in this object. `metadata` is absent, so `metadata.approvedBy` and `metadata.rejectedBy` are absent too.

The terminal prints a pretty-printed envelope with sorted keys: `ok` true, `command` `ticket`, and `data` the object above. The process exits 0.

The MCP result text is compact JSON with sorted keys: `ok` true, `command` `get_ticket`, and `data` the same object.

## What approve and reject print

`corridor approve` prints `data.ticketId` and `data.status`. `data.status` is `approved`. The approving name has no key in that envelope.

`corridor reject` prints `data.ticketId`, `data.status`, and `data.reason`. `data.status` is `rejected`. The rejecting name has no key in that envelope.

`desktop_reject_ticket` sets `data` to the ticket just stored. A passed name is in that object as `rejectedBy` and `metadata.rejectedBy`.

Approving a ticket is described in [Approval](approval.md). Rejecting a ticket is described in [Reject](reject.md). The redacted read is described in [Get ticket](ticket.md).
