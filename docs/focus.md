# Focus

LaconIQ Corridor sets the accessibility focused attribute on one element from a snapshot `@ref`. The command is `corridor focus`. The MCP tool is `desktop_focus`.

## What the call writes

On macOS, `MacOSAccessibilityDriver.performFocus` checks that the stored locator still matches the live element, resolves that element, and calls `AXUIElementSetAttributeValue` with `kAXFocusedAttribute` and true.

A successful write returns outcome `confirmed`, action `focus`, `sideEffectState` `confirmed`, and `isRetryable` false. The message is `Element '<refId>' focused successfully.` Metadata holds `refId` and `role`. `durationMs` is how long that attribute write took.

A failed write is `ACTION_FAILED`. The reason is `Failed to set focus attribute on '<refId>' (AXError: <raw>).`

The live check refuses an expired locator, a process that has exited or been recycled, a closed window, a modal covering a different window, a path index that is gone, or a role, subrole, identifier, or title hash that no longer matches. That failure is `TARGET_VERIFICATION_FAILED`. The same check runs when an approved ticket is consumed, and a failure invalidates the ticket.

## How focus shows up afterward

A snapshot copies `kAXFocusedAttribute` onto each element as `is_focused`. A missing attribute is stored as false.

`desktop_diff_snapshots` records a change of that field under `is_focused`. `from` and `to` are the strings `true` and `false`.

`desktop_find_elements` and `corridor find` build the query without a focus filter. The query type can match `is_focused`, and both entry points leave that field unset.

`corridor list-windows` stores `isFocused` false on every window. When `desktop_press` or `corridor press` is given a window, the press path reads `kAXFocusedWindowAttribute` on the target app and requires that window to be the focused one.

## MCP tool

`desktop_focus` is tool 10 in `ToolRegistry.allTools`. Its description is: `Set the accessibility focused attribute on an element. When approval is required, this returns a ticket instead of focusing.`

`readOnlyHint` is false. `destructiveHint` is false.

The published schema requires `ref` (for example `@s1:e2`) and allows `session_id`. `session_id` is the session where the ref was captured. The default is `default`. `additionalProperties` is false. The schema lists no `approval_ticket` field.

The server still reads `approval_ticket` or `approvalTicket` when the call includes one. It also accepts `refId` in place of `ref`, and `sessionId` in place of `session_id`.

The MCP launch sets `requireApprovalForMutations` to true. A call with no ticket resolves the ref in the session. When that session is not in human takeover, the server stores a ticket and returns `approval_required`. The attribute stays unchanged. The ticket action is `focus`. The stored arguments map `refId` to that ref. The instructions string is:

`A person runs 'corridor approve <ticketId>' in a terminal, then retries the same action with approval_ticket.`

That result is a normal tool result: `isError` is false. The JSON text inside it has `ok` false and `status` `approval_required`, plus `ticketId`, `ticket_id`, `action`, `refId`, `ref_id`, `targetDigest`, `target_digest`, `message`, `expiresAt`, `expires_at`, and `instructions`. The message is `Action 'focus' requires approval before execution.`

A missing `ref` is `MISSING_ARGUMENT`, with usage `Parameter 'ref' is required`.

A ref missing from the session is `ELEMENT_NOT_FOUND`: `Element with reference ID '<refId>' not found. Next: capture a fresh snapshot, then retry with a new ref.`

When the session control state is `human_takeover`, focus stops with `HUMAN_TAKEOVER_ACTIVE` and stores no ticket. The message tells a person to run `corridor release-takeover --session <sessionId>`, then retry.

## After a person approves

`corridor approve <ticketId>` marks the ticket approved. It leaves the focused attribute unchanged. The default approver recorded by the command is `cli_operator`. `--by` sets another name.

The call that writes the attribute is `desktop_focus` again, with the same ref and `approval_ticket`:

```json
{"ref": "@s1:e2", "approval_ticket": "<ticketId>"}
```

The server consumes the ticket when the stored action is `focus`, the ref matches, and the arguments digest for `refId` matches. If `session_id` is sent, it must be the session stored on the ticket. A caller id or space id stored on the ticket must match the current broker context. A mismatch returns before the ticket is consumed. The result of a match is `ok` true, `command` `focus`, and the action result from the attribute write.

A consumed ticket cannot be used again. Tickets last 15 minutes. Storage and the approve command are in [Approval](approval.md).

## Terminal command

```sh
corridor focus <refId>
corridor focus <refId> --session <id>
```

The help line is `Set the accessibility focused attribute`.

The terminal launch also sets `requireApprovalForMutations` to true. `corridor focus` resolves the ref and, when the session is not in human takeover, creates a ticket, prints the `approval_required` JSON, and exits `5`. Standard error receives `[WARN] Action 'focus' requires human approval. Ticket created: <ticketId>`.

That JSON includes `argumentsDigest`, `arguments_digest`, and `role`, along with the ticket id, action `focus`, ref, target digest, expiry, and the same instructions string.

The parser reads the positional ref and `--session` / `-s`. A `--session` before the verb sets that same session. The focus command has no `--approval-ticket` flag, so another `corridor focus` creates a new ticket. The write happens on the MCP retry above.

Exit `3` is a missing ref or a failed live check. Exit `1` is human takeover or a failed attribute write. Exit `2` is a retry whose action, ref, session, caller, space, or arguments do not match the ticket.

## Typing

`desktop_type` and `corridor type` are a separate action. On macOS, typing activates the target app when it is not already active, performs `AXPress`, sets `kAXFocusedAttribute` to true, and then posts keystrokes. `desktop_focus` is only the attribute write.

With `--mock`, the driver is `MockAccessibilityDriver`. Approval stays required on the command and on the MCP launch. After a focus ticket is consumed, that driver sets the matched element's `isFocused` to true, records an action named `focus`, and returns `Focused element <refId>`. Other elements keep the `isFocused` value they already had. The mock type path also sets `isFocused` true on the element it types into.

## Other platforms

The package platform is macOS 13. The native driver is `MacOSAccessibilityDriver`. On any other platform the executable uses `UnverifiedAccessibilityDriver`, which throws `UNVERIFIED` for focus. See [What it does not do](limits.md).
