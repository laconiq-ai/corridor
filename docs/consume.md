# Consume

LaconIQ Corridor accepts one stored ticket status in `ApprovalStore.consumeTicket`: `approved`, when `isExpired` is false and the digest of the stored locator equals `targetDigest`. That call writes status `consumed` and returns the ticket.

`pending`, `consumed`, `expired`, `rejected`, and `invalidated` throw in the status switch. Those five throws leave the file as it was.

`DesktopService.executeTicket` is the caller. It catches `ApprovalError` and throws `ServiceError.from`. The terminal prints that service error. The MCP tool returns it with `isError` true.

The method is `consumeTicket` in `Sources/LaconiqCore/Persistence/ApprovalStore.swift`. The caller is `executeTicket` in `Sources/LaconiqCore/Service/DesktopService.swift`.

The file is `$TMPDIR/laconiq-corridor-<uid>/approvals/ticket-<ticketId>.json`. `<uid>` is the numeric user id of the process. When `TMPDIR` is unset, that directory is under `/tmp`. The stored field is `status`.

`isExpired` is true when the current Unix time is greater than `expiresAt`. At the exact `expiresAt` instant, `isExpired` is false.

`consumeTicket` takes an exclusive lock, reads the file, and switches on `status`.

These calls reach `executeTicket` when a ticket id is supplied:

- `corridor click`, `corridor type`, `corridor set-value`, and `corridor press` with `--approval-ticket`
- `desktop_click`, `desktop_type`, `desktop_set_value`, `desktop_press`, and `desktop_focus` with `approval_ticket`

A read that happens before this switch is in [executeTicket](ticket-retry.md). Status writes after a successful consume are in [Ticket status](ticket-status.md).

## approved

`approved` is the status the switch lets through.

When `isExpired` is false and `ApprovalTicket.computeTargetDigest(locator:)` equals the stored `targetDigest`, `consumeTicket` rewrites the file and returns that ticket.

`status` is `consumed`. `metadata.consumedAt` is the current Unix time, stored as a string. `metadata.consumedByPid` is the process id, stored as a string. The action, both digests, the ref, the locator, `createdAt`, `expiresAt`, the session, `approvedBy`, `rejectedBy`, and `rejectionReason` stay as they were. Existing metadata keys stay, and those two keys are set.

The comparison is equality of the two hex strings. A stored `targetDigest` of `""` fails that equality. The expiry check below runs first, so an approved ticket with `isExpired` true throws before this comparison.

`executeTicket` uses the returned ticket for the driver call. Its own return to the terminal and the MCP server is the driver `ActionExecutionResult`, after the checks named in [Ticket status](ticket-status.md).

### Past expiresAt

When the file status is `approved` and `isExpired` is true, `consumeTicket` writes `status` `expired` and throws `ApprovalError.ticketExpired` with the stored `expiresAt`. The other fields stay as they were. The locator digest is left uncompared.

`executeTicket` maps that to `ServiceError.ticketExpired`. The code is `TICKET_EXPIRED`. The terminal exits `5`. The message is:

`TICKET_EXPIRED: Approval ticket '<ticketId>' expired at <expiresAt>. Tickets last 15 minutes, the same window as element locators. Next: run the action again, then approve the new ticket.`

`<expiresAt>` is the number stored on the ticket.

### Inside the window, digest differs

When the file status is `approved`, `isExpired` is false, and the recomputed locator digest differs from `targetDigest`, `consumeTicket` writes `status` `invalidated`. `metadata.invalidationReason` is `Tampered target digest`. It throws `ApprovalError.tamperedTargetDigest`. `expected` is the stored `targetDigest`. `actual` is the recomputed digest.

`executeTicket` maps that to `ServiceError.tamperedTargetDigest`. The code is `TAMPERED_TARGET_DIGEST`. The terminal exits `1`. The message is:

`TAMPERED_TARGET_DIGEST: Ticket '<ticketId>' target digest does not match. Expected '<stored>', computed '<live>'. Next: reject this ticket and run the action again to get a new one.`

## pending

The switch throws `ApprovalError.ticketNotApproved` with `currentStatus` `pending`. The file stays `pending`.

`executeTicket` maps that to `ServiceError.ticketNotApproved`. The code is `TICKET_NOT_APPROVED`. The terminal exits `5`. The message is:

`TICKET_NOT_APPROVED: Ticket '<ticketId>' cannot be executed because status is 'pending'. Next: a person runs corridor approve <ticketId>, then retry with approval_ticket.`

## consumed

The switch reads `metadata["consumedAt"]` and parses it with `Double`. A string that parses becomes `consumedAt` on `ApprovalError.ticketAlreadyConsumed`. A missing key, or a string `Double` cannot parse, leaves `consumedAt` nil. The file stays `consumed`.

`executeTicket` maps that to `ServiceError.ticketAlreadyConsumed`. The code is `TICKET_ALREADY_CONSUMED`. The terminal exits `1`.

With a parsed time:

`TICKET_ALREADY_CONSUMED: Approval ticket '<ticketId>' has already been used at <consumedAt>. Next: run the action again, then approve the new ticket.`

With no parsed time:

`TICKET_ALREADY_CONSUMED: Approval ticket '<ticketId>' has already been used. Next: run the action again, then approve the new ticket.`

## expired

The switch throws `ApprovalError.ticketExpired` with the stored `expiresAt`. The file stays `expired`.

The mapped code, the exit, and the message are the `TICKET_EXPIRED` sentence in the approved section above.

## rejected

The switch throws `ApprovalError.ticketRejected`. The reason is `rejectionReason` when that field is set. When that field is nil, the reason is `metadata["rejectionReason"]`. When both are nil, the reason is nil. An empty string is a set reason. The file stays `rejected`.

`executeTicket` maps that to `ServiceError.ticketRejected`. The code is `TICKET_REJECTED`. The terminal exits `1`. The message is:

`TICKET_REJECTED: Approval ticket '<ticketId>' was rejected: <reason>. Next: run the action again if it should still happen.`

`<reason>` is `No reason given` when the thrown reason is nil.

## invalidated

The switch throws `ApprovalError.ticketInvalidated`. The reason is `metadata["invalidationReason"]` when that key is present, including when the value is `""`. When the key is absent, the reason is `Unverified target`. The file stays `invalidated`.

`executeTicket` maps that to `ServiceError.ticketInvalidated`. The code is `TICKET_INVALIDATED`. The terminal exits `1`. The message is:

`TICKET_INVALIDATED: Approval ticket '<ticketId>' was invalidated: <reason> Next: run the action again to create a new ticket.`

The sentence has a space before `Next:` and no period after the reason.

## What the terminal and the tool return

The terminal prints JSON with `ok` false, `code` and `error_code` set to the code above, `message` and `error` set to that sentence, and `exit_code` and `exitCode` set to `5` or `1` as named in each section. The process exits with that same number.

The MCP tool result has `isError` true. Its text is JSON with `ok` false, `error.code` and `error_code` set to that code, and `error.message` and `message` set to that sentence.
