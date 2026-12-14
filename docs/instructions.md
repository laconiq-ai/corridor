# Ticket read instructions

LaconIQ Corridor builds the `instructions` string when a ticket read succeeds. `corridor ticket <ticketId>` and `desktop_get_ticket` each call `CorridorIdentity.approveInstruction(ticketId:)` and place the result on `RedactedTicketResponse`. The ticket file has no `instructions` key.

## The sentence

`approveInstruction` is in `Sources/LaconiqCore/CorridorIdentity.swift`.

```swift
public static func approveInstruction(ticketId: String) -> String {
    "A person runs '\(command) approve \(ticketId)' in a terminal, then retries the same action with approval_ticket."
}
```

`command` is the constant `corridor`. The function inserts the `ticketId` argument after `approve `, inside the single quotes. The return value is one line:

`A person runs 'corridor approve <ticketId>' in a terminal, then retries the same action with approval_ticket.`

Both readers pass `ticket.ticketId` from the `ApprovalTicket` that `getTicket` returned. Create stores that id with `UUID().uuidString` and writes `ticket-<ticketId>.json`. The read opens the file named with the id the caller passed. The sentence uses the `ticketId` decoded from that file.

`getTicket` calls `validateTicketId` on the requested id before it opens the file. The id must be non-empty, at most 64 characters, and made of letters, digits, `-`, and `_`. An id outside that set throws before a response is built, so the sentence on a successful read contains an id of that form.

The sentence takes nothing else from the ticket. `status`, `action`, `role`, the digests, and `expiresAt` stay out of it. `getTicket` sets `status` to `expired` on the object it returns when the stored status is `pending` and the current time is greater than `expiresAt`. That rewrite leaves `ticketId` as decoded, and the file on disk keeps `pending`. The sentence is the same for `pending`, `approved`, `consumed`, `rejected`, `expired`, and `invalidated`.

## Where the read attaches it

`DesktopService.getTicket` forwards to `ApprovalStore.getTicket`.

The terminal path is the `.ticket` case in `Sources/LaconiqCore/CLI/CLIRunner.swift`. After `getTicket` returns a ticket, it builds `RedactedTicketResponse` with `instructions: CorridorIdentity.approveInstruction(ticketId: ticket.ticketId)`. `printJSONEnvelope(command: "ticket", data: redacted)` encodes that value. The encoder uses `.prettyPrinted` and `.sortedKeys`. The envelope is `CommandEnvelope`: `ok` true, `command` `ticket`, `data` the redacted object, and `error` null. The process exits 0.

The MCP path is `desktop_get_ticket` in `dispatchToolExecution` in `Sources/LaconiqCore/Protocol/MCPServerEngine.swift`. `canonicalizeToolName` turns a tools/call named `get-ticket` or `get_ticket` into `desktop_get_ticket` before dispatch. The handler builds the same `RedactedTicketResponse` and returns `ok` true, `command` `get_ticket`, and `data` from `toJSONObject`. `toJSONObject` encodes with a default `JSONEncoder`, then reads that JSON back into an object. `encodeToolResult` writes the tool result with `isError` false. The text inside it is compact JSON with sorted keys.

`RedactedTicketResponse` is in `Sources/LaconiqCore/Protocol/MCPTypes.swift`. The coding key is `case instructions`, so the JSON name on both responses is `instructions`. The string uses single quotes and contains no backslash, so those quotes appear as written in the JSON text.

## The stored ticket

`ApprovalTicket` in `Sources/LaconiqCore/Persistence/ApprovalStore.swift` is the file model. Its coding keys are `ticketId`, `action`, `targetDigest`, `argumentsDigest`, `refId`, `locator`, `status`, `createdAt`, `expiresAt`, `sessionId`, `callerId`, `spaceId`, `metadata`, `approvedBy`, `rejectedBy`, and `rejectionReason`.

Create encodes that struct with sorted keys and writes `$TMPDIR/laconiq-corridor-<uid>/approvals/ticket-<ticketId>.json`. `<uid>` is the numeric user id of the process. When `TMPDIR` is unset, the directory is under `/tmp`. Approve, reject, consume, and invalidate encode `ApprovalTicket` again when they rewrite the file. The file has no `instructions` key. `getTicket` decodes `ApprovalTicket` and returns that value. The readers build the sentence after that return.

A missing file, and a path where `lstat` fails, make `getTicket` return nil. The terminal then prints `TICKET_NOT_FOUND` and exits 3. That error object has no `instructions` field. The MCP tool result has `isError` true and code `TICKET_NOT_FOUND`. That error object has no `instructions` field.

## The same sentence on other responses

`approveInstruction` also fills `instructions` on the `approval_required` object. The terminal `printApprovalRequired` sets that key. The MCP handlers for `desktop_click`, `desktop_type`, `desktop_set_value`, `desktop_press`, and `desktop_focus` set it when they return `approval_required`. Each call passes that ticket's `ticketId`.

`ServiceError.approvalRequired` appends the same sentence after `Next: ` in its description:

`APPROVAL_REQUIRED: Action '<action>' requires approval. Created ticket: <ticketId>. Next: A person runs 'corridor approve <ticketId>' in a terminal, then retries the same action with approval_ticket.`

The `initialize` result carries its own `instructions` string, assembled in `handleInitialize`. That string is described in [Initialize](initialize.md).

The ticket read command is described in [Get ticket](ticket.md). The other fields on the redacted object are described in [Redacted ticket](redacted.md).
