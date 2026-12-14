# Paused

People read **LaconIQ Corridor**.

When a command exits 5 because approval is required, stdout is one pretty-printed JSON object and a following newline. stdout is standard output. `printApprovalRequired` in [`Sources/LaconiqCore/CLI/CLIRunner.swift`](../Sources/LaconiqCore/CLI/CLIRunner.swift) builds the object. `JSONSerialization.data(withJSONObject:options:)` encodes it with `.sortedKeys` and `.prettyPrinted`. Those encoded bytes end at the closing `}`. The executable constructs `CLIRunner` with the default `stdoutWriter`, which is `print`. `print` writes that text to stdout and then appends a newline. `execute` returns `CLIExitCode.approvalRequired`. That raw value is `5`. The comment on the case reads "Action paused pending human approval (prints ticket ID)." [`Sources/laconiq-corridor/main.swift`](../Sources/laconiq-corridor/main.swift) calls `exit` with the value from `execute` on the command launch.

## Keys

`.sortedKeys` writes these fifteen keys in this order:

`action`, `arguments_digest`, `argumentsDigest`, `expires_at`, `expiresAt`, `instructions`, `ok`, `ref_id`, `refId`, `role`, `status`, `target_digest`, `targetDigest`, `ticket_id`, `ticketId`.

Each property line is indented two spaces. A colon has one space on each side.

`ok` is the Boolean `false`. `status` is the string `approval_required`.

The remaining keys are copied from the ticket. Where the payload lists two spellings, both hold the same value.

| Keys | Value |
| --- | --- |
| `action` | `ticket.action` |
| `arguments_digest`, `argumentsDigest` | `ticket.argumentsDigest` |
| `expires_at`, `expiresAt` | `ticket.expiresAt` |
| `ref_id`, `refId` | `ticket.refId` |
| `target_digest`, `targetDigest` | `ticket.targetDigest` |
| `role` | `ticket.locator.role` |
| `ticket_id`, `ticketId` | `ticket.ticketId` |
| `instructions` | `CorridorIdentity.approveInstruction(ticketId: ticket.ticketId)` |

`approveInstruction` in [`Sources/LaconiqCore/CorridorIdentity.swift`](../Sources/LaconiqCore/CorridorIdentity.swift) returns this sentence, with the ticket id in place of `<ticketId>`:

`A person runs 'corridor approve <ticketId>' in a terminal, then retries the same action with approval_ticket.`

The word `corridor` in that sentence is `CorridorIdentity.command`.

`ApprovalStore.createTicket` in [`Sources/LaconiqCore/Persistence/ApprovalStore.swift`](../Sources/LaconiqCore/Persistence/ApprovalStore.swift) sets `ticketId` to `UUID().uuidString`. That string is uppercase hexadecimal with hyphens, in the form `8-4-4-4-12`. It sets `expiresAt` to the creation time plus `defaultTTL`. `DesktopService` creates `ApprovalStore()` with the default TTL, `CorridorIdentity.expiryWindow`, which is `900` seconds. Both expiry keys are that same `Double`, written as one JSON number. A value whose fractional part is zero is written without a decimal point, so `1700000900.0` is written `1700000900`. A fractional value keeps a decimal point.

`targetDigest` is `DigestEngine.sha256` of `locator.canonicalTargetString`. `sha256` formats eight `UInt32` words with `%08x`, which is 64 lowercase hexadecimal digits. `argumentsDigest` is `""` when the argument dictionary is empty. Otherwise `computeArgumentsDigest` sorts the keys, joins `key=value` with `&`, and returns `sha256` of that string, again 64 lowercase hexadecimal digits. The commands below pass a non-empty argument dictionary into the ticket they pause on, so both argument keys are that 64-digit string.

A quotation mark, a backslash, or a control character inside a copied string is escaped in the JSON text. An apostrophe stays an apostrophe.

## Sample

This is the encoded object for a sample ticket. The id, digests, ref, role, action, and expiry below are sample field values. `ok`, `status`, the key order, the spacing, and the instruction sentence are what the writer emits for those values. `action` is `click`, the string `DesktopService.click` stores. The digest strings are 64-digit stand-ins. The expiry is the number `1700000900.5`, so both keys show a fractional JSON number. A live ticket uses `createdAt + 900`.

```json
{
  "action" : "click",
  "arguments_digest" : "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210",
  "argumentsDigest" : "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210",
  "expires_at" : 1700000900.5,
  "expiresAt" : 1700000900.5,
  "instructions" : "A person runs 'corridor approve 4F133C58-DD7F-4551-BE7E-175126F410EA' in a terminal, then retries the same action with approval_ticket.",
  "ok" : false,
  "ref_id" : "@s1:e2",
  "refId" : "@s1:e2",
  "role" : "AXButton",
  "status" : "approval_required",
  "target_digest" : "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
  "targetDigest" : "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
  "ticket_id" : "4F133C58-DD7F-4551-BE7E-175126F410EA",
  "ticketId" : "4F133C58-DD7F-4551-BE7E-175126F410EA"
}
```

After `print`, stdout for this result ends with `}` and a newline (`0x0A`).

If encoding throws, the `try?` in `printApprovalRequired` skips `stdoutWriter`. The function writes no stdout, and `execute` still returns `5`.

## Commands

The command launch builds `DesktopService` with `requireApprovalForMutations` set to true. The returns below call `printApprovalRequired` and return `5`. stderr receives a `[WARN]` line first. `logWarn` sends that line through `stderrWriter`. The warning lines are listed in [Streams](streams.md). The calls that reach this return are listed in [Exit 5](exit-five.md).

- `click` without `--approval-ticket` or `-t`, when the service result is `approvalRequired`. The stored action is `click`. stderr is `[WARN] Action 'click' requires human approval. Ticket created: <ticketId>`.
- `set-value` without a ticket, when the result is `approvalRequired`. The stored action is `set-value`. stderr is `[WARN] Action 'set-value' requires human approval. Ticket created: <ticketId>`.
- `focus`, when the result is `approvalRequired`. The stored action is `focus`. stderr is `[WARN] Action 'focus' requires human approval. Ticket created: <ticketId>`.
- `press` without a ticket, when the result is `approvalRequired`. The stored action is `press`. stderr is `[WARN] Action 'press' requires human approval. Ticket: <ticketId>`. The synthetic locator role is `AXApplication`, so `role` is `AXApplication`. `refId` is `@press:` plus the target pid.
- `type` without a ticket, when the service is `DesktopService`, approval is required, and the locator exists. The runner creates a ticket whose action is `type`, then writes this object. stderr is `[WARN] Action 'type' requires human approval. Ticket created: <ticketId>`. A result of `approvalRequired` from `service.type` writes the same object and the same warning.

`click`, `type`, `set-value`, and `press` with `--approval-ticket` or `-t` call `executeTicket`.

## Thrown `APPROVAL_REQUIRED`

`ServiceError.approvalRequired` in [`Sources/LaconiqCore/Service/ServiceTypes.swift`](../Sources/LaconiqCore/Service/ServiceTypes.swift) has `exitCode` `5` and `code` `APPROVAL_REQUIRED`. Its description is:

`APPROVAL_REQUIRED: Action '<action>' requires approval. Created ticket: <ticketId>. Next: A person runs 'corridor approve <ticketId>' in a terminal, then retries the same action with approval_ticket.`

The `ServiceError` catch calls `printJSONError` with that code and that description, then returns `err.exitCode`. `printJSONError` uses the same `.sortedKeys` and `.prettyPrinted` options and the same `stdoutWriter`. For this code, `code` stays `APPROVAL_REQUIRED`. The rewrite to `NOT_FOUND` applies only when the service code is `APP_NOT_FOUND`. `error_code` is `APPROVAL_REQUIRED`. `message` and `error` are the description. `exit_code` and `exitCode` are `5`. stderr for that catch is `[ERROR] ServiceError APPROVAL_REQUIRED`.

This is that object for action `click` and the sample ticket id above:

```json
{
  "code" : "APPROVAL_REQUIRED",
  "error" : "APPROVAL_REQUIRED: Action 'click' requires approval. Created ticket: 4F133C58-DD7F-4551-BE7E-175126F410EA. Next: A person runs 'corridor approve 4F133C58-DD7F-4551-BE7E-175126F410EA' in a terminal, then retries the same action with approval_ticket.",
  "error_code" : "APPROVAL_REQUIRED",
  "exit_code" : 5,
  "exitCode" : 5,
  "message" : "APPROVAL_REQUIRED: Action 'click' requires approval. Created ticket: 4F133C58-DD7F-4551-BE7E-175126F410EA. Next: A person runs 'corridor approve 4F133C58-DD7F-4551-BE7E-175126F410EA' in a terminal, then retries the same action with approval_ticket.",
  "ok" : false
}
```

`print` appends a newline after this object as well. The commands in the previous section return `ServiceActionResult.approvalRequired` and write the first object. The catch writes this second object when `ServiceError.approvalRequired` is thrown.
