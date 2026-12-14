# Redacted ticket

LaconIQ Corridor encodes `RedactedTicketResponse` when `corridor ticket <ticketId>` or `desktop_get_ticket` reads a stored approval ticket. Both paths copy the fields below from the `ApprovalTicket` that `getTicket` returns. `instructions` is built at read time.

The stored file uses the `ApprovalTicket` key names. The response uses the `RedactedTicketResponse` key names. `created_at` and `expires_at` are JSON numbers, Unix seconds.

## Fields the response returns

- `ticket_id` is the stored `ticketId`.
- `action` is the stored `action`.
- `ref_id` is the stored `refId`. Create copies `locator.refId` into that field.
- `role` is `locator.role`. The response property is optional. Both readers pass `locator.role`, which is a string, so the encoded object includes `role`.
- `status` is `status.rawValue` on the ticket `getTicket` returns. The raw values are `pending`, `approved`, `consumed`, `rejected`, `expired`, and `invalidated`.
- `target_digest` is the stored `targetDigest`.
- `arguments_digest` is the stored `argumentsDigest`. A ticket stored with no `argumentsDigest` key decodes as `""`, and that empty string is what the response returns.
- `created_at` is the stored `createdAt`.
- `expires_at` is the stored `expiresAt`.
- `instructions` is `A person runs 'corridor approve <ticketId>' in a terminal, then retries the same action with approval_ticket.` The id in that sentence is this ticket's id. The ticket file has no `instructions` key.

When the stored status is `pending` and the current time is greater than `expiresAt`, `getTicket` returns status `expired`. The file on disk keeps `pending`. The response copies that returned status.

## Stored fields the response leaves out

These `ApprovalTicket` fields stay off the response:

- `locator`, except the `role` copied into the response
- `sessionId`
- `callerId`
- `spaceId`
- `metadata`
- `approvedBy`
- `rejectedBy`
- `rejectionReason`

`callerId`, `spaceId`, `approvedBy`, `rejectedBy`, and `rejectionReason` are absent from the ticket file when nil. When the file has one of them, the response still leaves it out.

The locator fields left out are `refId`, `targetPid`, `bundleId`, `processStartTime`, `windowId`, `rootKind`, `pathIndices`, `subrole`, `identifier`, `titleHash`, `isSecure`, `createdAt`, and `expiresAt`. `bundleId`, `windowId`, `subrole`, `identifier`, and `titleHash` are absent from the file when nil. The nested `locator.refId` stays inside `locator`. The response `ref_id` is the ticket's own `refId`.

`metadata` is the string map on the ticket file. It holds the action's argument pairs, including typed text under `text`, a field value under `value`, and a key combination under `combo`. On create, the store also writes `createdAtIso`, `createdPid`, and `sessionId`, and writes `callerId` and `spaceId` when those values were passed. Approve adds `approvedAt`, and `approvedBy` when a name is given. Reject adds `rejectedAt`, `rejectedBy` when a name is given, and `rejectionReason` when a reason is given. Consume adds `consumedAt` and `consumedByPid`. Invalidate adds `invalidatedAt` and `invalidationReason`. A target-digest mismatch writes `invalidationReason` as `Tampered target digest`. The response carries `arguments_digest` for the argument map and leaves the map in the file.

`isExpired` is true when the current time is greater than `expiresAt`. It is computed. The file has no `isExpired` key, and the response has no `isExpired` key. `getTicket` uses it for the pending-to-expired status rewrite above.

The ticket file is described in [Approval store](store.md). The metadata keys are described in [Ticket metadata](metadata.md). The read command is described in [Get ticket](ticket.md).
