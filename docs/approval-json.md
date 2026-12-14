# Approval JSON

People read **LaconIQ Corridor**.

A command that pauses for approval writes one JSON object to standard output. `printApprovalRequired` in [`Sources/LaconiqCore/CLI/CLIRunner.swift`](../Sources/LaconiqCore/CLI/CLIRunner.swift) builds that object from the new `ApprovalTicket` and passes the text to `stdoutWriter`. The pause calls `logWarn`, then `printApprovalRequired`, then returns `CLIExitCode.approvalRequired`, which is `5`. The `[WARN]` line is in [Warn text](warn-text.md). Other exits of `5` are in [Exit 5](exit-five.md).

## Commands that pause

`CLIRunner.execute` builds `DesktopService` with `requireApprovalForMutations: true` when no service override is set. [`Sources/laconiq-corridor/main.swift`](../Sources/laconiq-corridor/main.swift) starts that runner for a command launch.

| Command | Call that reaches the printer |
| --- | --- |
| `click` | `service.click` returns `.approvalRequired`. The command has no `--approval-ticket` and no `-t`. |
| `type` | The service is a `DesktopService`, approval is required, and `getLocator` returns a locator. The runner stores the ticket and prints it. `service.type` returning `.approvalRequired` prints the same object. |
| `set-value` | `service.setValue` returns `.approvalRequired`. The command has no ticket flag. |
| `press` | `service.press` returns `.approvalRequired`. The command has no ticket flag. |
| `focus` | `service.focus` returns `.approvalRequired`. |

A `click`, `type`, `set-value`, or `press` that carries `--approval-ticket` or `-t` calls `executeTicket` and writes the success envelope from `printJSONEnvelope`. A destructive `press` writes `printJSONError` and returns `1` before any ticket is stored.

On the command launch, `type` takes the runner's own store-and-print return. That launch's service is a `DesktopService` with approval required, and `getLocator` has returned a locator.

## Writer

```swift
let payload: [String: Any] = [
    "ok": false,
    "status": "approval_required",
    "ticketId": ticket.ticketId,
    "ticket_id": ticket.ticketId,
    "action": ticket.action,
    "targetDigest": ticket.targetDigest,
    "target_digest": ticket.targetDigest,
    "argumentsDigest": ticket.argumentsDigest,
    "arguments_digest": ticket.argumentsDigest,
    "refId": ticket.refId,
    "ref_id": ticket.refId,
    "role": ticket.locator.role,
    "expiresAt": ticket.expiresAt,
    "expires_at": ticket.expiresAt,
    "instructions": CorridorIdentity.approveInstruction(ticketId: ticket.ticketId)
]
```

Each value is a `Bool`, a `String`, or a `Double`. The writer emits all fifteen keys.

`JSONSerialization.data(withJSONObject:options:)` uses `.sortedKeys` and `.prettyPrinted`. Indent is two spaces. A space sits on each side of `:`. Inside a string, `"` is escaped, `\` is escaped, and `/` is written as `\/`. The encoded text has no trailing newline. The default `stdoutWriter` is `print`, which appends a newline.

`.sortedKeys` writes the keys in this order:

1. `action`
2. `arguments_digest`
3. `argumentsDigest`
4. `expires_at`
5. `expiresAt`
6. `instructions`
7. `ok`
8. `ref_id`
9. `refId`
10. `role`
11. `status`
12. `target_digest`
13. `targetDigest`
14. `ticket_id`
15. `ticketId`

Each snake_case key comes before the camelCase key that holds the same value.

A whole-number `Double` is written without a decimal point. A fractional `Double` keeps a decimal fraction. The expiry pair below uses a fractional stand-in for `ticket.expiresAt`.

```json
{
  "action" : "click",
  "arguments_digest" : "<argumentsDigest>",
  "argumentsDigest" : "<argumentsDigest>",
  "expires_at" : 1763000899.5,
  "expiresAt" : 1763000899.5,
  "instructions" : "A person runs 'corridor approve <ticketId>' in a terminal, then retries the same action with approval_ticket.",
  "ok" : false,
  "ref_id" : "<refId>",
  "refId" : "<refId>",
  "role" : "<role>",
  "status" : "approval_required",
  "target_digest" : "<targetDigest>",
  "targetDigest" : "<targetDigest>",
  "ticket_id" : "<ticketId>",
  "ticketId" : "<ticketId>"
}
```

When encoding produces UTF-8 text, `stdoutWriter` receives it. When encoding fails, `printApprovalRequired` returns without calling `stdoutWriter`, and `execute` still returns `5`.

## Keys

### `action`

String. The value is `ticket.action`, the name passed to `ApprovalStore.createTicket`.

| Command | Value |
| --- | --- |
| `click` | `click` |
| `type` | `type` |
| `set-value` | `set-value` |
| `press` | `press` |
| `focus` | `focus` |

### `arguments_digest`

String. The value is `ticket.argumentsDigest`.

`createTicket` in [`Sources/LaconiqCore/Persistence/ApprovalStore.swift`](../Sources/LaconiqCore/Persistence/ApprovalStore.swift) sets it with `ApprovalTicket.computeArgumentsDigest`. An empty map returns `""`. A map that has pairs sorts the keys in Swift string order, writes each pair as `key=value`, joins the pairs with `&`, and returns `DigestEngine.sha256` of that string. The hex text is 64 lowercase characters. The encoding is in [Digest hex](digest-hex.md). The fields left outside the hash are in [Digests](digests.md).

The pause paths pass a non-empty map, so the printed value is that 64-character hex string. `String` on a `Bool` is `true` or `false`. A click with no `--headed` flag stores `headed` as `false`.

| Action | String that is hashed |
| --- | --- |
| `click` | `headed=true&refId=<refId>` or `headed=false&refId=<refId>` |
| `type` | `clearExisting=true&refId=<refId>&text=<text>` or the same string with `clearExisting=false` |
| `set-value` | `refId=<refId>&value=<value>` |
| `focus` | `refId=<refId>` |
| `press` | `app=<app>&combo=<combo>&windowId=<windowId>` |

`press` stores `windowId` as `""` when the command omitted a window id, and the hashed string still ends in `windowId=`.

The runner's `type` pause and `DesktopService.type` pass the same three keys: `refId`, `text`, and `clearExisting`.

### `argumentsDigest`

The same string as `arguments_digest`.

### `expires_at`

JSON number. The value is `ticket.expiresAt`, seconds since 1970 as a `Double`.

`createTicket` sets `now` to `Date().timeIntervalSince1970` and `expiresAt` to `now + defaultTTL`. `DesktopService` opens `ApprovalStore()` with no custom TTL. That store's `defaultTTL` is `CorridorIdentity.expiryWindow`, which is `900`. The command launch uses that store, so the printed number is the creation time plus 900 seconds.

### `expiresAt`

The same number as `expires_at`.

### `instructions`

String. `CorridorIdentity.approveInstruction` in [`Sources/LaconiqCore/CorridorIdentity.swift`](../Sources/LaconiqCore/CorridorIdentity.swift) returns:

```swift
"A person runs '\(command) approve \(ticketId)' in a terminal, then retries the same action with approval_ticket."
```

`command` is `corridor`. `ticketId` is the same id as `ticket_id`. The printed sentence is:

`A person runs 'corridor approve <ticketId>' in a terminal, then retries the same action with approval_ticket.`

The writer places that sentence in a JSON string. The single quotes stay single quotes.

### `ok`

Boolean `false`.

### `ref_id`

String. The value is `ticket.refId`.

`createTicket` copies `storedLocator.refId`. For `click`, `type`, `set-value`, and `focus`, that locator is the one loaded for the command's ref. For `press`, `DesktopService.press` builds a synthetic locator whose `refId` is `@press:` followed by the resolved application pid in decimal.

### `refId`

The same string as `ref_id`.

### `role`

String. The value is `ticket.locator.role`.

`ElementLocator.role` in [`Sources/LaconiqCore/Driver/DriverTypes.swift`](../Sources/LaconiqCore/Driver/DriverTypes.swift) is a `String`. For `click`, `type`, `set-value`, and `focus`, the printed role is the role on the loaded locator. For `press`, the synthetic locator sets `role` to `AXApplication`.

### `status`

The literal string `approval_required`.

The ticket written immediately before this print has `TicketStatus.pending`. This key carries the pause literal. The stored status remains `pending` in the ticket file.

### `target_digest`

String. The value is `ticket.targetDigest`.

`createTicket` sets it with `ApprovalTicket.computeTargetDigest`, which calls `DigestEngine.sha256` on `locator.canonicalTargetString`. The result is 64 lowercase hex characters. The seven fields inside that string are in [Digests](digests.md).

The hash runs on the locator passed into `createTicket`. The store then keeps a copy from `withExpiresAt` whose expiry is at least the ticket expiry. `withExpiresAt` leaves the hashed fields as they were.

For `press`, the synthetic locator sets `role` to `AXApplication`, `pathIndices` to an empty array, `identifier` to the parsed combo's `rawString`, and `titleHash` to `DigestEngine.sha256` of the resolved application name.

### `targetDigest`

The same string as `target_digest`.

### `ticket_id`

String. The value is `ticket.ticketId`.

`createTicket` sets `ticketId` to `UUID().uuidString`.

### `ticketId`

The same string as `ticket_id`.
