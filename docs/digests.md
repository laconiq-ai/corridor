# Digests

LaconIQ Corridor puts two strings on every approval ticket. The approval JSON and `desktop_get_ticket` call them `target_digest` and `arguments_digest`. The ticket file stores the same strings as `targetDigest` and `argumentsDigest`.

Both ticket strings come from `DigestEngine.sha256`. That function hashes the UTF-8 bytes of one string and returns 64 lowercase hex characters. Creating a ticket runs `ApprovalTicket.computeTargetDigest` and `ApprovalTicket.computeArgumentsDigest` before the file is written. Approve, reject, and consume copy the stored strings onto the updated ticket.

How a person approves a ticket is in [docs/approval.md](approval.md).

## target_digest

`computeTargetDigest` hashes `locator.canonicalTargetString`.

The string is seven fields joined by `|`:

```text
bundleId|windowId|path|role|subrole|identifier|titleHash
```

A nil `bundleId`, `windowId`, `subrole`, `identifier`, or `titleHash` becomes an empty field. The `|` separators stay, so the string still has six of them. `path` is `pathIndices` written as decimal integers and joined with `/`. Path `[0, 2]` is `0/2`. An empty path is an empty field. `role` is written as stored.

`createTicket` hashes the locator first. It then stores a copy from `withExpiresAt` whose `expiresAt` is at least the ticket expiry. `withExpiresAt` keeps every other locator field. The comment on that method says the target digest ignores `expiresAt`.

### What the included fields hold

On a snapshot element, `AXElementReader` sets `titleHash` from the raw title. The walk starts at `5381`, and each UTF-8 byte updates it with wrapping `hash = hash * 33 + byte`. The stored form is 16 lowercase hex characters. A missing title or an empty title stores nil, so that slot in the canonical string is empty. The raw title characters themselves are outside the canonical string. `identifier` on that locator is the accessibility identifier after truncation to the snapshot max string length. Characters past that limit are outside the locator, and outside `target_digest`.

The mock driver's `computeTitleHash` uses the same `5381` walk. It returns nil when `title` is nil. An empty title still produces the 16-hex string.

A press ticket uses a synthetic locator. `role` is `AXApplication`. `pathIndices` is empty. `identifier` is `keyCombo.rawString`, the trimmed combo string passed to `KeyCombo.parse`. `titleHash` is SHA-256 of the resolved application name, so that slot is 64 hex characters. `windowId` is the resolved window id when a window was requested, otherwise the window id passed in, which may be nil.

### Left out of target_digest

These `ElementLocator` fields sit outside the canonical string:

- `refId`
- `targetPid`
- `processStartTime`
- `rootKind`
- `isSecure`
- `createdAt`
- `expiresAt`

The element value, description, and bounds are outside it. The ticket action, session, caller, and space are outside it. `refId` remains on the ticket and on the locator. The seven fields above are the whole input to `target_digest`.

`consumeTicket` hashes the stored locator again and requires the same hex string as the stored `targetDigest`. `executeTicket` hashes it again after consume. That second check runs only when the stored `targetDigest` is non-empty. For every action other than `press`, `executeTicket` then calls `driver.verifyElement` on the stored locator. That live check is separate from `target_digest`.

## arguments_digest

`computeArgumentsDigest` takes a `[String: String]` map.

An empty map returns `""`. That empty string is what the ticket stores. A ticket file with no `argumentsDigest` key also decodes as `""`. A map that has pairs returns the 64-character hex form.

A map with at least one pair is sorted by key in Swift string order. Each pair is written `key=value`. The pairs are joined with `&`. The digest is SHA-256 of that string. Values are copied as stored. A value that contains `&` or `=` stays inside its own pair. The original key order is discarded by the sort.

### Keys each action hashes

These are the maps passed when the ticket is created:

- click: `refId`, and `headed` as `true` or `false`
- type: `refId`, `text`, and `clearExisting` as `true` or `false`
- set-value: `refId` and `value`
- focus: `refId`
- press: `combo`, `app`, and `windowId` (an empty string when no window id was passed)

`headed` is present for a click when the flag is false. `text` and `value` are the strings to type or to set, included as the pair values. The terminal `type` approval path uses the same three type keys.

`createApprovalTicket` copies every argument pair into `metadata`. The store then adds `createdAtIso`, `createdPid`, and `sessionId`, and adds `callerId` and `spaceId` when those values were passed. The digest is taken from the arguments map. Those added metadata keys stay outside it.

On resume, `extractArgumentsDictionary` rebuilds a map and `computeArgumentsDigest` runs on that map:

- click: `refId` from the ticket, and `headed` when that metadata key is present
- set-value: `refId`, and `value` when that metadata key is present
- focus: `refId`
- type: `refId`, and `text` and `clearExisting` when those metadata keys are present
- press: `combo`, `app`, and `windowId` when those metadata keys are present
- any other action: an empty map, which returns `""`

`executeTicket` compares that hex string with the stored `argumentsDigest` when the stored string is non-empty. A stored `""` leaves that comparison out. The same empty-string skip applies to the check against `expectedArguments` before the ticket is consumed. `consumeTicket` checks `targetDigest` and leaves `argumentsDigest` for `executeTicket`.

### Left out of arguments_digest

The hash input is the argument map above. These stay outside it:

- the action name
- the locator and `target_digest`
- status, `createdAt`, and `expiresAt`
- `sessionId`, `callerId`, and `spaceId` as ticket fields
- `approvedBy`, `rejectedBy`, and `rejectionReason`
- metadata the store adds: `createdAtIso`, `createdPid`, `sessionId`, `callerId`, `spaceId`
- metadata written later: `approvedAt`, `approvedBy`, `rejectedAt`, `rejectedBy`, `rejectionReason`, `consumedAt`, `consumedByPid`, `invalidationReason`
- the original key order

## Audit log

An audit event has its own `targetDigest` and `argumentsDigest` fields. Those names are camelCase on the event.

`AuditEmitter.emit` sets `argumentsDigest` by calling `computeArgumentsDigest` on the scrubbed argument map. A missing or empty argument map stores nil on the event.

Scrubbing replaces a value with `[REDACTED]` when the lowercased key contains any of these words: `text`, `value`, `secret`, `token`, `password`, `passcode`, `credential`, `ssn`, `api_key`, `auth`, `private`, `title`, `desc`, `description`, `label`, `window`, `content`, `input`, `query`, `message`, `checkpoint`, `reason`. The match is a substring, so `windowId` matches `window`.

After that key check, a bool becomes `true` or `false`. A number is kept when the lowercased key is in `verbatimKeys`. A string is kept when that key is in `verbatimKeys`, the string is at most 256 characters, and the string contains neither `UIElementNode` nor `"children":`. Every other value becomes `[REDACTED]`. `verbatimKeys` lists `ref`, `refid`, `session`, `session_id`, `sessionid`, `app`, `action`, `role`, `skeleton`, `headed`, `max_depth`, `maxdepth`, `max_elements`, `maxelements`, `limit`, `ticket_id`, `ticketid`, `approval_ticket`, `approvalticket`, `promptifneeded`, `clear`, `clearfirst`, `clearexisting`, `expected_role`, `expectedrole`, `operator_id`, `operatorid`, `combo`, `identifier`, `element_count`, `elementcount`, `status`, `outcome`, `error_code`, `errorcode`, and `pid`.

The emitter records the `targetDigest` string it was given. The ticket `arguments_digest` includes the `text` and `value` pair values. The audit `argumentsDigest` is the hash of the map after those keys have been replaced with `[REDACTED]`.
