# Click

LaconIQ Corridor presses one accessibility element identified by a snapshot `@ref`. The `corridor` command and the MCP server both start with approval required for that press. The first call stores a ticket and stops. A person approves the ticket in a terminal. The same click is then sent again with that ticket, and the press runs on that retry.

## Approval comes first

`DesktopService.click` loads the ref in the session, then reads `requireApprovalForMutations`. The command sets that flag to true in `CLIRunner`. The MCP launch sets it to true in `main.swift`. With the flag true, `click` creates a ticket whose action is `click` and whose arguments are `refId` and `headed`. It extends the stored locator until the ticket expires, and it returns `approvalRequired`. `performClick` runs on the approved retry.

`corridor approve <ticketId>` marks the ticket approved. The default approver recorded by that command is `cli_operator`. Approving leaves the element unpressed. MCP tools cannot approve tickets. The rest of the ticket lifetime, storage, and rejection rules are in [Approval](approval.md).

A ticket lasts 15 minutes (`900` seconds). The retry consumes an approved ticket that is still inside that window. Status `pending`, `rejected`, `expired`, `consumed`, or `invalidated` is refused, and the element stays unpressed. A consumed ticket cannot be used again.

If the session control state is `human_takeover`, the first call and the retry both stop before a press. The retry checks takeover before it consumes the ticket.

A ref that is missing from the session fails before a ticket is created. Capture it with a snapshot in that same session. The schema example shape is `@s1:e2`.

## Terminal

```sh
corridor click @s1:e2
```

The ref is a positional argument, or `--ref` / `-r`. The session is `--session`, `-s`, or `--session-id`. When the session is omitted, it is `default`.

That call exits `5`. Standard error includes:

`[WARN] Action 'click' requires human approval. Ticket created: <ticketId>`

Standard output is JSON with `ok` false and `status` `approval_required`. The object includes `ticketId`, `action` (`click`), `refId`, `role`, `targetDigest`, `argumentsDigest`, `expiresAt`, and `instructions`. The same ids and times are also present as `ticket_id`, `ref_id`, `target_digest`, `arguments_digest`, and `expires_at`. The instructions string is:

`A person runs 'corridor approve <ticketId>' in a terminal, then retries the same action with approval_ticket.`

Approve, then retry with the same ref:

```sh
corridor approve <ticketId>
corridor click @s1:e2 --approval-ticket <ticketId>
```

`--approval-ticket` / `-t` selects the ticket. A confirmed press exits `0` and prints an envelope with `ok` true and `command` `click`.

`--headed` is recorded on the ticket as the string `true` or `false`. The retry has to send the same value. A different value fails the arguments digest check before the ticket is consumed. The macOS press path leaves the flag unread.

## MCP tool

The tool name is `desktop_click`. The registry description is: `Press an element with AXPress or AXConfirm. No pointer click is sent. When approval is required, this returns a ticket instead of pressing.`

The schema requires `ref`. Optional fields are `approval_ticket` and `session_id`. `additionalProperties` is false. `readOnlyHint` is false. `destructiveHint` is true. It is tool 6 in [MCP tools](tools.md).

```json
{"ref": "@s1:e2", "session_id": "default"}
```

The tool result has `isError` false. The JSON text inside it has `ok` false and `status` `approval_required`. It includes `ticketId`, `action`, `refId`, `targetDigest`, `expiresAt`, `message`, and `instructions`. The message is `Action 'click' requires approval before execution.` The handler also copies the id, ref, digest, and expiry as `ticket_id`, `ref_id`, `target_digest`, and `expires_at`.

A person approves in a terminal, then the caller retries:

```json
{"ref": "@s1:e2", "approval_ticket": "<ticketId>", "session_id": "default"}
```

The server checks that the ticket action is `click`, that the ref matches, and that the arguments digest matches `refId` plus `headed`. On this path `headed` defaults to false, so a ticket created without a headed value matches a retry that also omits it. The published schema does not list `headed`. The handler still reads a boolean `headed` when one is present, and the first call and the retry have to agree.

A matching approved ticket returns `ok` true and `command` `click`.

The handler also accepts `refId`, `approvalTicket`, and `sessionId` as aliases of `ref`, `approval_ticket`, and `session_id`.

When `session_id` is omitted on the first call, the session is `default`. On the retry, the session is compared with the ticket when `session_id` is sent.

## What the press does

After the ticket is consumed, the macOS driver checks the locator and then presses.

`MacOSAccessibilityDriver.performClick` calls `verifyElement`. That check refuses an expired locator, a dead or recycled PID, a closed window, a target covered by another modal, a path that no longer exists, or a role, subrole, identifier, or title hash that no longer matches the stored locator. The matching live element is registered for the press. A failed check leaves the element unpressed. `executeTicket` runs this check once, and `performClick` runs it again.

`AXActionExecutor.performClick` then performs `AXPress`. On success the outcome is `confirmed`, the action is `click`, `sideEffectState` is `confirmed`, and the message is `Clicked element '<refId>' via native AXPress action.` Metadata records `actionType` `AXPress` and the locator role.

If `AXPress` fails, the executor performs `AXConfirm`. Success uses the same outcome, with `actionType` `AXConfirm` and the message `Clicked element '<refId>' via native AXConfirm action.`

If both actions fail, the driver raises `unsupportedInputMode`. The reason names the ref and role, includes both AX error codes, and states that coordinate-based pointer events are eliminated by safety policy. The registry description says the same limit in short form: no pointer click is sent.

## Mock and other platforms

`corridor --mock` still requires approval. After approval, `MockAccessibilityDriver.performClick` verifies the locator, runs that node's click handler, records action `click`, and returns outcome `confirmed` with the message `Clicked element <refId>`. That driver does not perform `AXPress` or `AXConfirm`.

On a platform other than macOS, the executable uses `UnverifiedAccessibilityDriver`. Its `performClick` throws `UNVERIFIED`. See [What it does not do](limits.md).
