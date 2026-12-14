# Approval store

LaconIQ Corridor writes each approval ticket as one JSON file. `ApprovalStore` encodes `ApprovalTicket` with lexicographically sorted keys and no extra whitespace. A nil value is omitted, so that key is absent. The commands that approve and reject a ticket are in [Approval](approval.md).

## File

The default directory is `$TMPDIR/laconiq-corridor-<uid>/approvals`. `<uid>` is the numeric user id of the process. When `TMPDIR` is unset, the directory is under `/tmp`. A store opened with a base directory writes in that directory.

The file name is `ticket-<ticketId>.json`. On create, `<ticketId>` is `UUID().uuidString`: 36 uppercase hexadecimal characters with hyphens. Opening the file later requires an id of 1 to 64 characters using only letters, digits, `-`, and `_`.

The approvals directory is mode `0700`, owned by the current user, and a real directory. The ticket file is mode `0600`, owned by the current user, and a regular file. Create writes a temporary file beside the destination and renames it into place. Approve, reject, consume, invalidate, and an expiry update take an exclusive lock and rewrite that same file.

The bytes are UTF-8. Keys at every object are sorted lexicographically. `:` and `,` have no space after them, and the file is a single line.

## Top-level keys

These keys are always present:

- `action` is the action string passed to `createTicket`.
- `argumentsDigest` is a 64-character lowercase SHA-256 hex digest, or `""` when the argument map is empty.
- `createdAt` is a JSON number, Unix seconds at creation.
- `expiresAt` is a JSON number: `createdAt` plus the store TTL. The default TTL is 900 seconds. A TTL below 0 is treated as 0.
- `locator` is the element locator object.
- `metadata` is an object whose values are strings.
- `refId` is `locator.refId`.
- `sessionId` is the session string. The default is `default`.
- `status` is `pending`, `approved`, `consumed`, `rejected`, `expired`, or `invalidated`.
- `targetDigest` is a 64-character lowercase SHA-256 hex digest of the locator canonical target string.
- `ticketId` is the id in the file name.

These keys are present only when a value was stored:

- `approvedBy`
- `callerId`
- `rejectedBy`
- `rejectionReason`
- `spaceId`

A whole number is written without a decimal point. `0` stays `0`. `1732982460.5` stays `1732982460.5`.

## Locator

`locator` is the locator passed to `createTicket`, with one change: `expiresAt` becomes the later of the locator expiry and the ticket expiry.

These keys are always present:

- `createdAt`, a JSON number, Unix seconds
- `expiresAt`, a JSON number, Unix seconds
- `isSecure`, a JSON boolean
- `pathIndices`, a JSON array of numbers; an empty path is `[]`
- `processStartTime`, a JSON number
- `refId`, a string
- `role`, a string
- `rootKind`, `application` or `window`
- `targetPid`, a JSON number

These keys are present only when a value was stored:

- `bundleId`
- `identifier`
- `subrole`
- `titleHash`
- `windowId`

## Digests

`targetDigest` is SHA-256 of this string. A missing part is empty:

`bundleId|windowId|path|role|subrole|identifier|titleHash`

`path` is `pathIndices` joined with `/`. Expiry, pid, ref, and `isSecure` sit outside that string. Raising `locator.expiresAt` leaves `targetDigest` unchanged.

`argumentsDigest` is `""` when the argument map is empty. Otherwise it is SHA-256 of the pairs sorted by key, each `key=value`, joined with `&`. The written object uses `argumentsDigest` for that map. The metadata map passed into `createTicket` is stored as given, and the store then sets the keys in the next section. A store key replaces a caller entry of the same name.

## Metadata the store sets

On create, the store sets:

- `createdAtIso` to that same creation instant in UTC, whole seconds, shape `2024-11-30T16:01:00Z`. The fractional part of `createdAt` is dropped.
- `createdPid` to the process id, as a decimal string.
- `sessionId` to the same session id stored at the top level.
- `callerId`, when a caller id was passed. The same string is the top-level `callerId`.
- `spaceId`, when a space id was passed. The same string is the top-level `spaceId`.

Later writes add decimal text of a Unix time, fraction included, or a process id. Those metadata values are strings. `createdAt` and `expiresAt` stay JSON numbers.

- Approve sets `approvedAt`. A passed name is also stored as `approvedBy`, under `metadata` and at the top level.
- Reject sets `rejectedAt`. A passed name is stored as `rejectedBy`, and a passed reason as `rejectionReason`, under `metadata` and at the top level.
- A successful consume sets `consumedAt` and `consumedByPid`.
- A target-digest mismatch during consume sets `invalidationReason` to `Tampered target digest`.
- Invalidate sets `invalidatedAt` and `invalidationReason` to the reason it was given. The top-level `rejectionReason` is set to that same reason.

## What each write stores

Create stores `status` `pending`. `approvedBy`, `rejectedBy`, and `rejectionReason` are absent.

A ticket is still live when the current time is less than or equal to `expiresAt`. It is past its lifetime when the current time is greater than `expiresAt`.

Approve of a live `pending` ticket stores `approved` and `metadata.approvedAt`.

Approve of a `pending` ticket past its lifetime stores `expired` and leaves the other fields as they were. The call then fails.

Reject of a `pending` ticket stores `rejected` and `metadata.rejectedAt`. A pending ticket past its lifetime can still be stored as `rejected`. Approve and consume are the writes that store `expired`.

Consume of a live `approved` ticket whose locator still hashes to `targetDigest` stores `consumed`, `metadata.consumedAt`, and `metadata.consumedByPid`.

Consume of an `approved` ticket past its lifetime stores `expired`.

Consume of a live `approved` ticket whose locator hash differs from `targetDigest` stores `invalidated` and sets `metadata.invalidationReason` to `Tampered target digest`. `invalidatedAt` stays absent on this write.

Invalidate stores `invalidated` from any current status. It sets `metadata.invalidatedAt`, `metadata.invalidationReason`, and the top-level `rejectionReason` to the given reason. `approvedBy` and `rejectedBy` stay as they were.

A read leaves the file unchanged. For a `pending` ticket past its lifetime, `getTicket` returns `expired` while the file still says `pending`. `purgeExpiredTickets` deletes a file whose `expiresAt` is already past and leaves no replacement file.

## Example

A pending ticket for action `click`, an empty argument map, session `default`, and a locator with no bundle, window, subrole, identifier, or title hash. The file is one line. The listing is broken across lines. Key order matches the file.

```json
{
  "action": "click",
  "argumentsDigest": "",
  "createdAt": 1732982460.5,
  "expiresAt": 1732983360.5,
  "locator": {
    "createdAt": 1732982460.5,
    "expiresAt": 1732983360.5,
    "isSecure": false,
    "pathIndices": [0, 2],
    "processStartTime": 0,
    "refId": "@s1:e2",
    "role": "AXButton",
    "rootKind": "application",
    "targetPid": 42
  },
  "metadata": {
    "createdAtIso": "2024-11-30T16:01:00Z",
    "createdPid": "<pid>",
    "sessionId": "default"
  },
  "refId": "@s1:e2",
  "sessionId": "default",
  "status": "pending",
  "targetDigest": "<64 lowercase hex digits>",
  "ticketId": "<uuid>"
}
```

`createdAtIso` is `createdAt` with the fraction dropped. `locator.expiresAt` equals the ticket `expiresAt` when the ticket lifetime is the later of the two. `targetDigest` is SHA-256 of `||0/2|AXButton|||`.
