# Exit 5

LaconIQ Corridor uses process exit 5 when an action pauses for a person, and when a stored ticket is still pending or past its expiry. `CLIExitCode.approvalRequired` in `Sources/LaconiqCore/CLI/CLIRunner.swift` is `5`. The comment on that case reads "Action paused pending human approval (prints ticket ID)."

`Sources/laconiq-corridor/main.swift` takes the command launch when the arguments omit `--mcp` and the first argument is anything other than `mcp`. That launch builds a `CLIRunner` and calls `exit` with the `Int32` from `execute`. The MCP launch calls `exit` with `0` after the server returns, or with `1` when startup throws. A tool failure on the MCP launch stays in the JSON-RPC response, and the process keeps running.

`ServiceError.exitCode` in `Sources/LaconiqCore/Service/ServiceTypes.swift` returns `5` for `approvalRequired`, `ticketNotApproved`, and `ticketExpired`. The command runner's `ServiceError` catch prints a JSON error and returns `err.exitCode`. Its `ApprovalError` catch maps the error with `ServiceError.from` and returns that same number. The `DriverError` and `ReferenceStoreError` arms of `ServiceError.from` produce none of these three cases.

The command launch constructs `DesktopService` with `requireApprovalForMutations` set to true.

## Paused action

A paused action is `ServiceActionResult.approvalRequired`. The runner prints an approval payload on standard output, writes a warning on standard error, and returns `CLIExitCode.approvalRequired.rawValue`. That return is the process exit.

The payload is JSON with `ok` false and `status` `approval_required`. Its fields are `ticketId`, `ticket_id`, `action`, `targetDigest`, `target_digest`, `argumentsDigest`, `arguments_digest`, `refId`, `ref_id`, `role`, `expiresAt`, `expires_at`, and `instructions`. `instructions` is `CorridorIdentity.approveInstruction`:

`A person runs 'corridor approve <ticketId>' in a terminal, then retries the same action with approval_ticket.`

The payload lists those fields. The process exit is 5.

### click

`corridor click <ref>` without `--approval-ticket` or `-t` calls `DesktopService.click`. That method checks the session for human takeover, loads the locator, and, with approval required, stores a ticket whose action is `click`. The arguments are `refId` and `headed`. It returns `approvalRequired`. The warning is:

`[WARN] Action 'click' requires human approval. Ticket created: <ticketId>`

`corridor click` with `--approval-ticket` or `-t` calls `executeTicket`. Exit 5 on that call is one of the thrown errors below.

### set-value

`corridor set-value <ref> <value>` without a ticket calls `DesktopService.setValue`. With approval required, the stored action is `set-value`. The arguments are `refId` and `value`. The warning is:

`[WARN] Action 'set-value' requires human approval. Ticket created: <ticketId>`

`corridor set-value` with a ticket calls `executeTicket`.

### focus

`corridor focus <ref>` has no ticket flag. `DesktopService.focus` stores a ticket whose action is `focus` and whose argument is `refId`, then returns `approvalRequired`. The warning is:

`[WARN] Action 'focus' requires human approval. Ticket created: <ticketId>`

The command runner calls `executeTicket` from click, type, set-value, and press. Focus stays on the pause return.

### press

`corridor press <combo> --app <app>` without a ticket calls `DesktopService.press` after the runner has parsed the combo. A destructive combo returns from the runner before the service runs, and the process exits 1. The service then reads `allowPhysicalKeyboard`. The command launch leaves that flag false until `--enable-keyboard`, `--allow-physical-keyboard`, `-k`, or `LACONIQ_ALLOW_KEYBOARD=1`. With the flag false, `press` throws `ServiceError.pilotKeyboardDisabled` and the process exits 1. With the flag true and approval required, `press` stores a ticket whose action is `press` and returns `approvalRequired`. The warning is:

`[WARN] Action 'press' requires human approval. Ticket: <ticketId>`

`corridor press` with a ticket calls `executeTicket`. `consumeTicket` runs before the keyboard check inside `executeTicket`, so a pending or expired ticket on that resume still exits 5 when typing is off.

### type

`corridor type <ref> <text>` without a ticket, when the service object is `DesktopService` and approval is required, reads the locator in the runner. A missing locator throws `ServiceError.elementNotFound`, and the process exits 3. When the locator exists, the runner calls `approvalStore.createTicket` with action `type` and arguments `refId`, `text`, and `clearExisting`, extends the locator until `expiresAt`, prints the payload, and returns 5. This return runs before `service.type`, so this path leaves the keyboard flag unread.

The executable's command launch uses `DesktopService` with approval required, so `type` takes this path. When the service is some other object, or when that flag is false, the runner calls `service.type` and returns 5 when the result is `approvalRequired`. The warning on both returns is:

`[WARN] Action 'type' requires human approval. Ticket created: <ticketId>`

`corridor type` with a ticket calls `executeTicket`.

A service stand-in that returns `approvalRequired` for `click`, `set-value`, `press`, `focus`, or `type` produces this same exit 5 from the result switch.

## Thrown errors that exit 5

The catch prints JSON with `ok` false, `code` and `error_code` set to the code below, `message` and `error` set to the sentence below, and `exit_code` and `exitCode` set to `5`. `CLIExitCode(rawValue:)` accepts 5, so those fields match the process exit. Standard error is `[ERROR] ServiceError <code>` when the thrown value is already a `ServiceError`. It is `[ERROR] ApprovalError <code>` when the thrown value is an `ApprovalError` that maps to one of these cases. `DesktopService` maps `ApprovalError` to `ServiceError` before the runner sees it, so the executable writes the `ServiceError` line.

`isExpired` is true when the current Unix time is greater than `expiresAt`. At the exact `expiresAt` instant, `isExpired` is false. A new ticket sets `expiresAt` to `createdAt` plus `CorridorIdentity.expiryWindow`, which is 900 seconds.

### approvalRequired

The code is `APPROVAL_REQUIRED`. The description is:

`APPROVAL_REQUIRED: Action '<action>' requires approval. Created ticket: <ticketId>. Next: A person runs 'corridor approve <ticketId>' in a terminal, then retries the same action with approval_ticket.`

The source contains this case on `ServiceError`. The pause return above uses `ServiceActionResult.approvalRequired` and prints that payload. A thrown `ServiceError.approvalRequired` would print this sentence and exit 5. The current call sites return the action result.

### ticketNotApproved

`ApprovalStore.consumeTicket` throws `ApprovalError.ticketNotApproved` when the file status is `pending`. `currentStatus` is `.pending`. The file stays `pending`. The status switch throws this before it reads `isExpired`, so a pending ticket past `expiresAt` throws `ticketNotApproved`. `getTicket` can return that same file with an in-memory status of `expired`, and that read leaves the file unchanged.

`executeTicket` maps the throw to `ServiceError.ticketNotApproved`. The code is `TICKET_NOT_APPROVED`. The description is:

`TICKET_NOT_APPROVED: Ticket '<ticketId>' cannot be executed because status is 'pending'. Next: a person runs corridor approve <ticketId>, then retry with approval_ticket.`

The status word in that sentence is the raw value on the error. The only construction passes `pending`.

These commands reach `consumeTicket` when `--approval-ticket` or `-t` is set, after `executeTicket` has accepted the action, the ref, the session, the caller, the space, and the arguments digest:

- `corridor click`
- `corridor type`
- `corridor set-value`
- `corridor press`

A mismatch on those earlier checks throws its own `ServiceError`, and the process exits 2 or 1. `consumeTicket` runs after those checks pass.

### ticketExpired

The code is `TICKET_EXPIRED`. The description is:

`TICKET_EXPIRED: Approval ticket '<ticketId>' expired at <expiresAt>. Tickets last 15 minutes, the same window as element locators. Next: run the action again, then approve the new ticket.`

`<expiresAt>` is the number stored on the ticket.

`ApprovalStore` throws `ApprovalError.ticketExpired` in three places. `ServiceError.from` maps each one to `ServiceError.ticketExpired`.

`approveTicket` throws it when the file status is `pending` and `isExpired` is true. It writes `status` `expired`, then throws, with the stored `expiresAt`. `corridor approve <ticketId>` is the command that calls `DesktopService.approveTicket`. A file whose status is already something other than `pending` throws `invalidStatusTransition` from the guard above this check, and the process exits 2. `corridor reject` on a pending ticket writes `rejected`, and the process exits 0. That reject path leaves `isExpired` unread.

`consumeTicket` throws it when the file status is `expired`. The file stays `expired`.

`consumeTicket` throws it when the file status is `approved` and `isExpired` is true. It writes `status` `expired`, then throws. The locator digest stays uncompared.

The click, type, set-value, and press resumes listed under `ticketNotApproved` are the command calls that reach those two `consumeTicket` throws.
