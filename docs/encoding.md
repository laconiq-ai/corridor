# Encoding

People read **LaconIQ Corridor**.

Approval tickets, session locators, and session locks are stored as JSON files. This page describes the bytes those writers produce.

## Files

Tickets are `ticket-<ticketId>.json` under `$TMPDIR/laconiq-corridor-<uid>/approvals/`. `<uid>` is the numeric user id of the process. When `TMPDIR` is unset, the directory starts at `/tmp`. `ApprovalStore` in `Sources/LaconiqCore/Persistence/ApprovalStore.swift` writes each ticket. `createTicket` writes the first version. `writeTicket` rewrites that same file when the status changes. Both set `outputFormatting` to `[.sortedKeys]`.

Locators for one session live together in `session-<sessionId>.json` under `$TMPDIR/laconiq-corridor-<uid>/`. `ReferenceStore.writeSessionRecordAtomic` in `Sources/LaconiqCore/Persistence/ReferenceStore.swift` encodes the whole `SessionRecord`, including its `locators` map. That encoder also uses `[.sortedKeys]`. A ticket file embeds one `ElementLocator` on the `locator` key, and the ticket encoder writes that object with the same settings.

Session locks are `session-lock-<sessionId>.json` in `$TMPDIR/laconiq-corridor-<uid>/`. `SessionLockManager.writeUnlocked` in `Sources/LaconiqCore/Governance/SessionLockManager.swift` encodes a `SessionLockRecord` with `JSONEncoder()` at the default formatting, then writes those bytes with an atomic replace.

## Compact JSON

The three writers leave the document compact. The file body is the encoder output: one JSON object, with no spaces around `:` or `,`, and with no trailing newline.

A lock record that has a session id and control state `available`, and no other fields set, is encoded as:

```json
{"session_id":"default","control_state":"available"}
```

Top-level times are JSON numbers. On a ticket those are `createdAt` and `expiresAt`. On a locator they are `processStartTime`, `createdAt`, and `expiresAt`. On a session file they are `createdAt`, `updatedAt`, and `expiresAt`. On a lock they are `locked_at`, `expires_at`, and `takeover_at` when those keys are present. A ticket's `metadata` object holds strings.

## Sorted keys

Ticket files and locator files sort every object's keys in lexicographic order. The sort covers the nested `locator` object, each value in `locators`, and the string keys of `metadata` and `locators`. `[.sortedKeys]` is the only output option those writers set, so the sorted document stays compact.

A session lock file keeps `SessionLockRecord` encode order. Keys that are present come out in this sequence:

1. `session_id`
2. `control_state`
3. `locked_by`
4. `locked_at`
5. `expires_at`
6. `takeover_reason`
7. `takeover_at`
8. `last_verified_checkpoint`

## Omitted nil keys

Optional properties are left out when the value is nil. The key is absent.

`ApprovalTicket` and `ElementLocator` decode with a custom `init(from:)`. Encoding for both is synthesized, and so is encoding for `SessionRecord` and `SessionLockRecord`. A nil optional contributes no key.

On a ticket, these keys are omitted while nil:

- `callerId`
- `spaceId`
- `approvedBy`
- `rejectedBy`
- `rejectionReason`

On an `ElementLocator`, these keys are omitted while nil. This applies to the `locator` object inside a ticket and to each value in a session file's `locators` map:

- `bundleId`
- `windowId`
- `subrole`
- `identifier`
- `titleHash`

On a session file, these keys are omitted while nil:

- `appPid`
- `bundleId`

On a session lock, these keys are omitted while nil:

- `locked_by`
- `locked_at`
- `expires_at`
- `takeover_reason`
- `takeover_at`
- `last_verified_checkpoint`

An empty string, an empty array, and an empty object are written. A ticket with no arguments stores `argumentsDigest` as `""` and `metadata` as `{}`. A locator with no path stores `pathIndices` as `[]`. A session with no locators stores `locators` as `{}`.

These keys are always written:

- Ticket: `ticketId`, `action`, `targetDigest`, `argumentsDigest`, `refId`, `locator`, `status`, `createdAt`, `expiresAt`, `sessionId`, `metadata`
- Locator: `refId`, `targetPid`, `processStartTime`, `rootKind`, `pathIndices`, `role`, `isSecure`, `createdAt`, `expiresAt`
- Session file: `sessionId`, `createdAt`, `updatedAt`, `expiresAt`, `locators`
- Lock: `session_id`, `control_state`

Ticket, locator, and session keys use the Swift property names. Lock keys use the snake_case names in `SessionLockRecord.CodingKeys`. `status` is a `TicketStatus` raw value: `pending`, `approved`, `consumed`, `rejected`, `expired`, or `invalidated`. `rootKind` is `application` or `window`. `control_state` is `available`, `agent_locked`, `human_takeover`, or `suspended`.
