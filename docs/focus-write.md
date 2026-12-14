# When focus writes kAXFocusedAttribute

LaconIQ Corridor writes `kAXFocusedAttribute` on the later retry of a focus ticket. The call that creates the ticket stores the ticket and leaves the attribute as it already stands.

## Ticket creation

`corridor focus <refId>` and `desktop_focus` without a ticket both call `DesktopService.focus`. The `corridor` binary and `corridor mcp` each build `DesktopService` with `requireApprovalForMutations` set to true.

`focus` resolves the ref in the session. The session is the `--session` value, the MCP `session_id` (or `sessionId`), or `default`. When that session's control state is `human_takeover`, the call throws `HUMAN_TAKEOVER_ACTIVE` and stores no ticket. The message tells a person to run `corridor release-takeover --session <sessionId>`, then retry.

Otherwise `createApprovalTicket` writes a ticket whose action is `focus`. The arguments map `refId` to that ref, and the same pair is copied into the ticket metadata. The ticket file holds the locator, the target digest, and the arguments digest. The locator in the session store is extended to the ticket's `expiresAt`. That lifetime is 15 minutes (900 seconds).

`focus` returns `.approvalRequired` on that branch. `verifyLiveTargetOrThrow` and `driver.performFocus` come after the return, so this call never reaches them. `kAXFocusedAttribute` stays as it was.

The MCP tool result has `isError` false. The JSON text has `ok` false and `status` `approval_required`, plus `ticketId`, `ticket_id`, `action`, `refId`, `ref_id`, `targetDigest`, `target_digest`, `message`, `expiresAt`, `expires_at`, and `instructions`. The message is `Action 'focus' requires approval before execution.` The instructions string is:

`A person runs 'corridor approve <ticketId>' in a terminal, then retries the same action with approval_ticket.`

The published `desktop_focus` schema lists `ref` and `session_id` only. The handler still reads `approval_ticket` or `approvalTicket` when the retry includes one, and it accepts `refId` in place of `ref`.

The terminal prints the approval object, including `argumentsDigest`, `arguments_digest`, and `role`, and exits `5`. Standard error receives `[WARN] Action 'focus' requires human approval. Ticket created: <ticketId>`.

The focus parser reads the positional ref and `--session` / `-s`. It has no `--approval-ticket` flag. Another `corridor focus` creates another ticket. The attribute write is the MCP retry below.

`corridor approve <ticketId>` calls `ApprovalStore.approveTicket`. A pending ticket that has not expired becomes `approved`, and the file records `approvedBy`. With no `--by`, that name is `cli_operator`. The command writes the ticket file. `kAXFocusedAttribute` stays as it was.

## The later retry

`desktop_focus` with `approval_ticket` calls `DesktopService.executeTicket`. The expected action is `focus`, the expected ref is that same ref, and the expected arguments map `refId` to the ref. A `session_id` on the call has to match the session stored on the ticket. A caller id or space id stored on the ticket has to match the current broker context.

Those checks run before `consumeTicket`. A mismatch returns with the ticket still stored, and the attribute stays as it was. `consumeTicket` continues for an approved ticket that has not expired. A pending, rejected, expired, consumed, or invalidated ticket stops in the store.

After the ticket is consumed, the service checks the target digest and the arguments digest again. It then calls `verifyElement`, because the action is `focus`. A failed live check invalidates the ticket. The live check reads process, window, path, role, subrole, identifier, and title hash, then registers the element in `RefRegistry`. `kAXFocusedAttribute` stays as it was through that check.

The `focus` arm then calls `driver.performFocus`.

## The macOS write

`MacOSAccessibilityDriver.performFocus` runs `verifyElement` again, resolves the element from `RefRegistry`, and calls `AXActionExecutor.performFocus`. That method is the write:

```swift
AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
```

A successful result has outcome `confirmed`, action `focus`, `sideEffectState` `confirmed`, and `isRetryable` false. The message is `Element '<refId>' focused successfully.` Metadata holds `refId` and `role`. `durationMs` is how long that attribute write took. The MCP body is `ok` true, `command` `focus`, and that result.

A failed set is `ACTION_FAILED`. The reason is `Failed to set focus attribute on '<refId>' (AXError: <raw>).` The ticket is already consumed.

## When approval is off

`DesktopService.focus` calls `performFocus` on the same turn when `requireApprovalForMutations` is false. `DesktopServiceConfiguration.default` uses false. The `corridor` binary and `corridor mcp` pass true, so those launches create the ticket first and write the attribute on the later retry.

## Other assignments of the same attribute

`AXActionExecutor.performType` sets `kAXFocusedAttribute` to true after `AXPress`, waits 50 milliseconds, and then posts keystrokes. That write belongs to the type action, on a type ticket and its own retry.

`ActionBridge.focus` and `ActionBridge.type` contain the same set call. The focus command and `desktop_focus` reach `AXActionExecutor.performFocus`. No source file in this tree calls `ActionBridge`.

With `--mock`, the retry uses `MockAccessibilityDriver.performFocus`. That driver sets the matched node's `isFocused` to true and records an action named `focus`. The `AXUIElementSetAttributeValue` call for `kAXFocusedAttribute` stays in `AXActionExecutor.performFocus`.

A snapshot reads `kAXFocusedAttribute` in `AXElementReader` and stores the value as `is_focused`. A missing attribute is stored as false. That read is separate from this write.

See [Focus](focus.md) and [Approval](approval.md).
