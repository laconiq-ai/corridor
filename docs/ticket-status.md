# Ticket status

LaconIQ Corridor stores each approval ticket with one status. `TicketStatus` has six values: `pending`, `approved`, `consumed`, `rejected`, `expired`, and `invalidated`. The file is `$TMPDIR/laconiq-corridor-<uid>/approvals/ticket-<ticketId>.json`. `<uid>` is the numeric user id of the process. When `TMPDIR` is unset, that directory is under `/tmp`. The stored field is `status`.

`isExpired` is true when the current Unix time is greater than `expiresAt`. At the exact `expiresAt` instant, `isExpired` is false.

How a person approves a ticket is in [Approval](approval.md).

## pending

`ApprovalStore.createTicket` writes `pending` on the new file.

The terminal runner and the MCP server each build `DesktopService` with `requireApprovalForMutations` set to true, so these calls take the create path:

- `corridor click`, `corridor set-value`, `corridor press`, and `corridor focus` call `click`, `setValue`, `press`, and `focus`. Each of those calls `createApprovalTicket`, which calls `createTicket`.
- `corridor type` calls `approvalStore.createTicket` from the terminal runner.
- `desktop_click`, `desktop_type`, `desktop_set_value`, `desktop_press`, and `desktop_focus`, sent without `approval_ticket`, call those same service methods. `click`, `setValue`, `type`, `press`, and `focus` then call `createApprovalTicket`.

## approved

`ApprovalStore.approveTicket` writes `approved` when the file status is `pending` and `isExpired` is false.

`corridor approve <ticketId>` calls `DesktopService.approveTicket`, which calls `approveTicket`. The stored approver is `--by`, or `cli_operator` when `--by` is omitted.

`desktop_approve_ticket` throws `unsupportedOperation` and leaves the stored status as it was.

## rejected

`ApprovalStore.rejectTicket` writes `rejected` when the file status is `pending`.

`corridor reject <ticketId>` calls `DesktopService.rejectTicket`, which calls `rejectTicket`. The stored rejector is `--by`, or `cli_operator` when `--by` is omitted. `--reason` is stored as the rejection reason.

`desktop_reject_ticket` calls the same service method. A sent `rejected_by` (or `rejectedBy`) and a sent `reason` are stored with the status.

## consumed

`ApprovalStore.consumeTicket` writes `consumed` when the file status is `approved`, `isExpired` is false, and the digest of the stored locator matches `targetDigest`.

`DesktopService.executeTicket` calls `consumeTicket`. These calls reach it when an approval ticket is supplied:

- `corridor click`, `corridor type`, `corridor set-value`, and `corridor press` with `--approval-ticket`
- `desktop_click`, `desktop_type`, `desktop_set_value`, `desktop_press`, and `desktop_focus` with `approval_ticket`

`corridor focus` takes a ref and a session. That command calls `focus`, which writes a new `pending` ticket. It has no `--approval-ticket` argument.

## expired

`approveTicket` writes `expired` when the file status is `pending` and `isExpired` is true, then throws `ticketExpired`. `corridor approve` is the call that reaches that write.

`consumeTicket` writes `expired` when the file status is `approved` and `isExpired` is true, then throws `ticketExpired`. The resume calls listed under `consumed` are the calls that reach that write.

## invalidated

`consumeTicket` writes `invalidated` when the file status is `approved`, `isExpired` is false, and the digest computed from the stored locator differs from `targetDigest`. The stored reason is `Tampered target digest`. The call then throws `tamperedTargetDigest`.

`ApprovalStore.invalidateTicket` writes `invalidated` over the status already in the file. `executeTicket` calls it after `consumeTicket` has stored `consumed`:

- The target digest computed again differs from `targetDigest`. The reason is `Tampered target digest detected.`
- The arguments digest computed from the ticket metadata differs from `argumentsDigest`. The reason is `Tampered arguments digest detected.`
- For `click`, `type`, `set-value`, and `focus`, `verifyElement` throws. The reason is the driver error text.
- For those same four actions, the verification outcome is unverified. The reason is `verificationOutcome.reason`.

`press` skips `verifyElement`. A press resume still writes `invalidated` from the digest check inside `consumeTicket`, and from the two digest checks inside `executeTicket`.

## A read when the file is still pending

`getTicket` is the read. `corridor ticket <ticketId>` and `desktop_get_ticket` both call `DesktopService.getTicket`, which calls `getTicket`. Both copy `ticket.status.rawValue` into the response field `status`.

When the file status is `pending` and the current time is greater than `expiresAt`, `getTicket` returns status `expired`. `corridor ticket` prints `data.status` as `expired`. `desktop_get_ticket` returns `data.status` as `expired`. The file on disk keeps `pending`. The next read of that file returns `expired` again.

`listTickets` returns the status stored in each file. A file that still says `pending` after `expiresAt` is listed as `pending`.
