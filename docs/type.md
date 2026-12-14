# Type and set-value

People read **LaconIQ Corridor**.

LaconIQ Corridor puts text into one element from a snapshot `@ref` in two ways. `desktop_type` and `corridor type` post keystrokes when typing is on. `desktop_set_value` and `corridor set-value` write the accessibility value. Both wait for a person to approve a ticket before the element changes.

## Type

`desktop_type` is tool 7 in `ToolRegistry.allTools`. Its description is: `Type text into an element when typing is enabled. clearFirst clears the field first. When approval is required, this returns a ticket instead of typing.`

`readOnlyHint` is false. `destructiveHint` is true.

The published schema requires `ref` (for example `@s1:e2`) and `text`. Optional fields are `clearFirst` (boolean), `approval_ticket`, and `session_id`. `session_id` is the session where the ref was captured. The default is `default`. `additionalProperties` is false.

The server also accepts `refId` for `ref`, `clear` for `clearFirst`, `approvalTicket` for `approval_ticket`, and `sessionId` for `session_id`. A missing `ref` or `text` is `MISSING_ARGUMENT`, with usage `Parameters 'ref' and 'text' are required`.

`clearFirst` defaults to false. The server stores it on the ticket as `clearExisting`, using the strings `true` and `false`. `TypeOptions` also carries `typingIntervalMs` (default 15) and `pressReturnAfter` (default false). The MCP tool and the terminal command set only `clearExisting`.

On macOS, after the live check, `AXActionExecutor.performType` brings the target application forward when that app is inactive, waits 150 milliseconds, performs `AXPress`, sets `kAXFocusedAttribute` to true, and waits 50 milliseconds. It then posts one key-down and one key-up per character. Each event carries that character as a Unicode string. The wait between characters is `typingIntervalMs`. A character whose event cannot be built is skipped. The loop posts those characters onto the field as it already stands. It leaves `pressReturnAfter` unread.

A finished type returns outcome `acknowledged`, action `type`, `sideEffectState` `acknowledged`, `isRetryable` false, and `durationMs` 0. The message is `Dispatched typed text to element '<refId>'.` The message and metadata leave the typed text out.

## Set-value

`desktop_set_value` is tool 8. Its description is: `Set an element's accessibility value without sending keystrokes. When approval is required, this returns a ticket instead of writing.`

`readOnlyHint` is false. `destructiveHint` is true.

The published schema requires `ref` and `value`. Optional fields are `approval_ticket` and `session_id`. `additionalProperties` is false. The server also accepts `refId`, `approvalTicket`, and `sessionId`. A missing `ref` or `value` is `MISSING_ARGUMENT`, with usage `Parameters 'ref' and 'value' are required`.

On macOS, `performSetValue` checks the live element, resolves it, and calls `AXUIElementSetAttributeValue` with `kAXValueAttribute` and the string. A successful write returns outcome `confirmed`, action `set-value`, `sideEffectState` `confirmed`, and `isRetryable` false. The message is `Successfully set value on element '<refId>'.` Metadata holds `refId` and `role`. `durationMs` is how long that attribute write took. The message and metadata leave the value out.

A failed write is `ACTION_FAILED`. The reason is `Failed to set accessibility value attribute on '<refId>' (AXError: <raw>).`

Set-value runs while typing is off. The keyboard-disabled text says: `set-value writes the accessibility value without keystrokes.`

## Live check

When either action reaches the macOS driver, the live check refuses an expired locator, a process that has exited or been recycled, a closed window, a modal covering a different window, a path index that is gone, or a role, subrole, identifier, or title hash that no longer matches. That failure is `TARGET_VERIFICATION_FAILED`. The same check runs when an approved ticket is consumed, and a failure invalidates the ticket.

## Approval

The MCP launch and the terminal launch set `requireApprovalForMutations` to true. The first successful pause stores a ticket and returns `approval_required`. The element stays unchanged. A person runs `corridor approve <ticketId>`. That command marks the ticket approved and records `cli_operator` unless `--by` sets another name. It leaves the element unchanged. The caller retries the same action with the same ref, the same text or value, the same `clearFirst` or `--clear`, and `approval_ticket`.

The MCP result for a new ticket is a normal tool result: `isError` is false. The JSON text inside it has `ok` false and `status` `approval_required`, plus `ticketId`, `ticket_id`, `action`, `refId`, `ref_id`, `targetDigest`, `target_digest`, `message`, `expiresAt`, `expires_at`, and `instructions`. The message is `Action '<action>' requires approval before execution.` The action is `type` or `set-value`. The instructions string is:

`A person runs 'corridor approve <ticketId>' in a terminal, then retries the same action with approval_ticket.`

The terminal prints that JSON and also `argumentsDigest`, `arguments_digest`, and `role`. It exits `5`. Standard error receives `[WARN] Action '<action>' requires human approval. Ticket created: <ticketId>`.

The retry consumes the ticket when the stored action matches, the ref matches, and the arguments digest matches. For type the digest covers `refId`, `text`, and `clearExisting`. For set-value the digest covers `refId` and `value`. When `session_id` is sent, it has to be the session stored on the ticket. A caller id or space id stored on the ticket has to match the current broker context. A mismatch returns before the ticket is consumed and exits `2`.

A consumed ticket stays consumed. Tickets last 15 minutes (`900` seconds). Creating a ticket extends the session locator until that expiry, so the retry can still resolve the ref.

`desktop_approve_ticket` is rejected. MCP tools cannot approve tickets. `corridor ticket <ticketId>` and `desktop_get_ticket` return the redacted view: status, digests, ref, role, and expiry. That view leaves out the typed text and the value. The ticket file keeps both so the retry can perform the action. Storage, reject, and expiry are in [Approval](approval.md).

### Type ticket on the terminal

`corridor type`, with approval required, looks up the ref and creates the ticket in the command. That first call skips the typing flag and skips the human-takeover check. A missing ref is `ELEMENT_NOT_FOUND` and exit `3`.

The retry is `corridor type` with `--approval-ticket` (`-t`). That call checks takeover before it consumes the ticket. After consume, typing has to be on. With typing off, the code is `PILOT_KEYBOARD_DISABLED` and exit `1`, and the ticket is already consumed. Turn typing on for that retry with `LACONIQ_ALLOW_KEYBOARD=1` or `--enable-keyboard`, `--allow-physical-keyboard`, or `-k`.

`corridor mcp` turns typing on. `desktop_type` checks takeover, confirms typing is on, and then stores the ticket. Keystrokes wait for the approved retry. That retry checks typing again before it posts them.

### Set-value ticket

`corridor set-value` and `desktop_set_value` call `DesktopService.setValue`. That call checks takeover, resolves the ref, and stores the ticket. A session in `human_takeover` stops with `HUMAN_TAKEOVER_ACTIVE` and stores no ticket. The message tells a person to run `corridor release-takeover --session <sessionId>`, then retry.

The retry sends the same ref and the same value with `approval_ticket`. The consumed ticket reads the value from its stored metadata and writes `kAXValueAttribute`.

## Calls

```json
{"ref": "@s1:e2", "text": "hello"}
```

```json
{"ref": "@s1:e2", "text": "hello", "clearFirst": true, "approval_ticket": "<ticketId>"}
```

```json
{"ref": "@s1:e2", "value": "hello"}
```

```json
{"ref": "@s1:e2", "value": "hello", "approval_ticket": "<ticketId>"}
```

```sh
corridor type <refId> <text>
corridor type <refId> --text <text> --clear --session <id>
corridor type <refId> <text> --approval-ticket <ticketId> --enable-keyboard
corridor set-value <refId> <value>
corridor set-value --ref <refId> --value <value> --session <id>
corridor set-value <refId> <value> --approval-ticket <ticketId>
```

The help lines are `Type text. Typing is on for mcp; other commands need --enable-keyboard` and `Set an accessibility value without keystrokes`.

`--ref` (`-r`) sets the ref. `--text` sets the type string. Remaining words after the ref join with spaces when `--text` is absent. `--value` (`-v`) sets the value the same way. `--clear` stores `clearExisting` true. `--approval-ticket` (`-t`) replays an approved ticket. `--session` (`-s`) or `--session-id` selects the session. A `--session` before the verb sets that same session. The default session is `default`.

A missing ref, text, or value on the terminal is `INVALID_ARGUMENTS` and exit `2`. The message is `Missing required argument: <refId>`, `<text>`, or `<value>`.

A successful MCP retry returns `ok` true. `command` is `type` or `set_value`, and `data` is the action result. A successful terminal retry prints that action result under `command` `type` or `set-value`.

## Mock

With `--mock`, the driver is `MockAccessibilityDriver`. Approval stays required. After a type ticket is consumed, that driver sets `isFocused` true. When `clearExisting` is true it replaces the element value with the text. When `clearExisting` is false it appends the text. It records an action named `type` and returns `Typed text into element <refId>` with outcome `confirmed`.

After a set-value ticket is consumed, the mock driver replaces the element value, records an action named `set-value`, and returns `Set value of element <refId>` with outcome `confirmed`.

## Other platforms

The package platform is macOS 13. The native driver is `MacOSAccessibilityDriver`. On any other platform the executable uses `UnverifiedAccessibilityDriver`, which throws `UNVERIFIED` for type and set-value. See [What it does not do](limits.md).

See [MCP tools](tools.md), [Approval](approval.md), and [Guardrails](guardrails.md).
