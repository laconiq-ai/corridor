# Reject

LaconIQ Corridor can refuse a pending approval ticket. The ticket status becomes `rejected`. The click, type, set-value, press, or focus that created the ticket is left unperformed.

A person does this in a terminal with `corridor reject`. An agent does it with the MCP tool `desktop_reject_ticket`. That tool is in the registry of seventeen. A person approves with `corridor approve`, which is a terminal command.

How a ticket is created, and the 15-minute lifetime, are in [Approval](approval.md).

## Command

```sh
corridor reject <ticketId>
```

`--reason` (`-r`) stores a reason. `--by` (`-b`) stores who rejected it. Both accept a `--flag=value` form. The help line lists `--reason`. The parser also accepts `--by`.

Omit `--by` and the command records `cli_operator`. Omit `--reason` and the printed reason is an empty string. The stored reason stays unset.

```sh
corridor reject <ticketId> --by "Ada" --reason "Wrong control"
```

Success prints a JSON envelope and exits `0`. The encoder sorts keys and pretty-prints them. The fields are:

```json
{
  "command": "reject",
  "data": {
    "reason": "Wrong control",
    "status": "rejected",
    "ticketId": "<ticketId>"
  },
  "ok": true
}
```

`data.status` is the stored status. With no `--reason`, `data.reason` is `""`.

A missing ticket id exits `2` with code `INVALID_ARGUMENTS` and message `Missing required argument: <ticketId>`.

## MCP tool

`desktop_reject_ticket` requires `ticket_id`. `rejected_by` and `reason` are optional. The server also accepts `ticketId` and `rejectedBy`.

```json
{"ticket_id": "<ticketId>", "rejected_by": "Ada", "reason": "Wrong control"}
```

The tool result has `isError` false. The text inside it is JSON with `ok` true, `command` `reject_ticket`, and `data` set to the stored ticket. `data.status` is `rejected`. Omit `rejected_by` and the ticket leaves `rejectedBy` unset. There is no `cli_operator` default on this tool.

A missing `ticket_id` fails with `MISSING_ARGUMENT` and usage `Parameter 'ticket_id' is required`.

## What is written

Reject runs when the stored status is `pending`. It takes an exclusive lock on the ticket file, then rewrites that file in place.

`createdAt`, `expiresAt`, the action, both digests, the ref, the locator, and the session stay as they were. `metadata.rejectedAt` is the current time in seconds since 1970, stored as a string. A passed name is stored on `rejectedBy` and `metadata.rejectedBy`. A passed reason is stored on `rejectionReason` and `metadata.rejectionReason`.

The file is:

`$TMPDIR/laconiq-corridor-<uid>/approvals/ticket-<ticketId>.json`

`<uid>` is the numeric user id of the process. When `TMPDIR` is unset, the directory is under `/tmp`.

Reject leaves `expiresAt` alone. A pending ticket that is already past that time can still become `rejected`. Approve and consume are the calls that notice expiry and store status `expired`.

The ticket id must be 1 to 64 characters, using only letters, numbers, `-`, and `_`. A UUID from an approval response fits. An empty id, a longer id, or any other character fails with `SERIALIZATION_ERROR` and exit `1`. The message names the reason, then `Next: retry the command.`

The file must be a regular file owned by the current user. A symlink is `STORAGE_PERMISSION_DENIED` (exit `4`). A different owner is `INSECURE_STORAGE` (exit `4`). A lock that cannot be taken is `LOCK_ACQUISITION_FAILED` (exit `1`).

## After a reject

`corridor ticket <ticketId>` still reads the file. `status` is `rejected`. Typed text stays omitted. The `instructions` string on that read is still:

`A person runs 'corridor approve <ticketId>' in a terminal, then retries the same action with approval_ticket.`

That string does not make the ticket usable. Run the action again if it should still happen. That creates a new ticket.

A later consume of this ticket fails and the command exits `1`:

`TICKET_REJECTED: Approval ticket '<ticketId>' was rejected: No reason given. Next: run the action again if it should still happen.`

A stored reason replaces `No reason given`. A retry that names a different action, ref, session, caller, space, or argument digest fails on that mismatch before consume.

The rejected file stays on disk.

Takeover pauses click, type, set-value, press, focus, and ticket consumption. `corridor reject` and `desktop_reject_ticket` still update a pending ticket during that pause. Calling the original action again during takeover stops on the takeover lock before it reports `TICKET_REJECTED`.

A target-digest or arguments-digest failure tells you to reject this ticket and run the action again. That message does not change the ticket. Reject is a separate call.

## When reject refuses

A missing file exits `3`:

`TICKET_NOT_FOUND: Approval ticket '<ticketId>' was not found. Next: check the id. If it expired, run the action again.`

Any status other than `pending` exits `2`:

`INVALID_STATUS_TRANSITION: Cannot move ticket '<ticketId>' from '<status>' to 'rejected'. Next: run corridor ticket <ticketId> and follow the status it shows.`

`approved`, `consumed`, `rejected`, `expired`, and `invalidated` all take that path. A second reject of the same ticket fails this way.
