# Rejection reason

LaconIQ Corridor stores a rejection reason on the approval ticket file. `corridor ticket` and `desktop_get_ticket` return a redacted view of that file. The reason remains on the file.

## Where it is written

`corridor reject` and `desktop_reject_ticket` call `rejectTicket(ticketId:rejectedBy:reason:)`. The call runs when the stored status is `pending`. It takes an exclusive lock on the ticket file and rewrites that file in place. A pending ticket past `expiresAt` can still be stored as `rejected`.

The file is:

`$TMPDIR/laconiq-corridor-<uid>/approvals/ticket-<ticketId>.json`

`<uid>` is the numeric user id of the process. When `TMPDIR` is unset, the directory is under `/tmp`.

Pass a reason string and that same string is written in two places:

- the top-level key `rejectionReason`
- `metadata.rejectionReason`

Both values are JSON strings. The file encoder sorts keys and writes one compact object. Leave the reason out and both keys stay absent. An empty string is stored as `""`.

The terminal flag is `--reason` (`-r`), including `--reason=<text>`. The MCP argument is `reason`.

```sh
corridor reject <ticketId> --reason "Wrong control"
```

```json
{"ticket_id": "<ticketId>", "reason": "Wrong control"}
```

The same write sets `metadata.rejectedAt` to the current time in seconds since 1970, as a string. A passed name is stored on `rejectedBy` and `metadata.rejectedBy`. With `--by` omitted, the terminal command stores `cli_operator`. With `rejected_by` omitted, `desktop_reject_ticket` leaves `rejectedBy` absent.

`invalidateTicket(ticketId:reason:)` also sets the top-level `rejectionReason`. That value is the invalidation reason, and the same text is `metadata.invalidationReason`. An existing `metadata.rejectionReason` stays as it was.

## What the ticket reads return

`corridor ticket <ticketId>` and `desktop_get_ticket` both call `getTicket(ticketId:)`. A tools/call named `get-ticket` or `get_ticket` is canonicalized to `desktop_get_ticket` before the read.

`getTicket` decodes the file, so the ticket in memory includes `rejectionReason` when the file has that key. Each handler then builds a `RedactedTicketResponse`. The encoded `data` object has these keys:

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

`status` is the stored status. After a reject it is `rejected`. `instructions` is built at read time. The reason text has no key in this object.

The terminal prints a pretty-printed envelope with sorted keys: `ok` true, `command` `ticket`, and `data` the object above. The process exits 0.

The MCP result text is compact JSON with sorted keys: `ok` true, `command` `get_ticket`, and `data` the same object.

## What reject itself prints

These responses come from the reject call.

`corridor reject` prints `data.reason` from the text passed to this command. Omit `--reason` and `data.reason` is `""`. The file then has no `rejectionReason` key. `data.status` is `rejected`. `data.ticketId` is the id.

`desktop_reject_ticket` sets `data` to the ticket just stored. A passed reason is in that object as `rejectionReason` and `metadata.rejectionReason`.

Rejecting a ticket is described in [Reject](reject.md). The redacted read is described in [Get ticket](ticket.md).
