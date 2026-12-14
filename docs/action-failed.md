# ACTION_FAILED

People read **LaconIQ Corridor**.

`ACTION_FAILED` is the `code` on `ServiceError.actionExecutionFailed`. That case exits `1`.

On macOS, three attribute writes throw `DriverError.actionExecutionFailed`. `MacOSAccessibilityDriver` lets that error through. `DesktopService` copies the action and the reason into `ServiceError.actionExecutionFailed`. A fourth throw uses the same driver error when a press cannot build its keyboard events. `SessionLockManager.acquireLock` throws the service error directly.

## Set-value

`AXActionExecutor.performSetValue` writes the string with:

```swift
AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, value as CFTypeRef)
```

Any result other than `.success` throws `DriverError.actionExecutionFailed`. The action is `set-value`. The reason is `Failed to set accessibility value attribute on '<refId>' (AXError: <raw>).` `<raw>` is that `AXError` raw value.

`desktop_set_value` and `corridor set-value` reach this write on the approved retry. The call passes `approval_ticket` or `approvalTicket`, or the terminal flag `--approval-ticket` / `-t`. `executeTicket` consumes the ticket, checks the digests, runs the live element check, and then calls `performSetValue`. The ticket file is already `consumed` when the attribute write throws. This path leaves that status as it is.

The first call, with no ticket, stores a pending ticket and returns `approval_required`. It does not write `kAXValueAttribute`.

## Focus

`AXActionExecutor.performFocus` writes focus with:

```swift
AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
```

Any result other than `.success` throws `DriverError.actionExecutionFailed`. The action is `focus`. The reason is `Failed to set focus attribute on '<refId>' (AXError: <raw>).`

`desktop_focus` reaches this write when the call includes `approval_ticket` or `approvalTicket`. `executeTicket` consumes the ticket before `performFocus`. A failed write leaves the ticket `consumed`.

`corridor focus` reads the ref and `--session` / `-s`. It has no approval-ticket flag. With approval required, that command stores a pending ticket and exits `5`. The focus attribute write is the later `desktop_focus` retry.

## Type, when the field is cleared first

`AXActionExecutor.performType` throws `DriverError.actionExecutionFailed` from one write. That write runs when `options.clearExisting` is true:

```swift
AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, "" as CFTypeRef)
```

Any result other than `.success` throws. The action is `type`. The reason is `Failed to clear existing text on '<refId>' (AXError: <raw>).` The throw happens before the keystroke loop.

The same method also performs `AXPress` and sets `kAXFocusedAttribute` to true. Those two results are discarded. A character whose key-down or key-up event cannot be built is skipped, and the loop continues.

`desktop_type` stores `clearFirst`, or `clear`, on the ticket as `clearExisting` (`true` or `false`). `corridor type` stores `--clear` the same way. The empty-string write runs on the approved retry when that stored value is `true`.

Typing has to be on before this write. `corridor mcp` turns typing on. A terminal command turns it on with `--enable-keyboard`, `--allow-physical-keyboard`, `-k`, or `LACONIQ_ALLOW_KEYBOARD=1`. When typing is off, `executeTicket` throws `PILOT_KEYBOARD_DISABLED` and does not call `performType`.

The ticket is already `consumed` when the clear write throws.

## Press, when the keyboard events cannot be built

`AXActionExecutor.performPress` throws `DriverError.actionExecutionFailed` when `CGEvent` cannot build the key-down and key-up pair. The action is `press`. The reason is `Failed to create CGEvent keyboard events.`

That throw is after the typing check, the destructive-shortcut check, and the frontmost-application checks. A shortcut that is blocked, a combo the mapper does not recognize, or a target that is not frontmost uses a different error.

`desktop_press` and `corridor press` reach this throw on the approved retry, and only when typing is on. `executeTicket` consumes the ticket before `performPress`.

## Session lock

`SessionLockManager.acquireLock` throws `ServiceError.actionExecutionFailed` when the session is `agentLocked`, the lock is unexpired, and `lockedBy` is a different agent. The action is `session-lock`. The reason is `Session '<sessionId>' is locked by '<lockedBy>'. Wait for that lock to expire, or retry as that same caller.` A missing `lockedBy` is the word `unknown`.

The throw happens before `writeUnlocked`, so the lock file stays as it was. No call site in this tree calls `acquireLock`.

## What the caller receives

`DriverError.actionExecutionFailed` describes itself as:

`ACTION_FAILED: Action '<action>' failed: <reason>`

`ServiceError.actionExecutionFailed` describes itself as:

`ACTION_FAILED: Action '<action>' failed: <reason> Next: read the reason, capture a fresh snapshot if the screen changed, then retry.`

`DesktopService` throws the service error. `corridor` and `corridor mcp` print that second sentence.

A terminal retry that hits the failure writes one pretty-printed JSON object to standard output, with sorted keys:

- `ok` is false.
- `code` is `ACTION_FAILED`.
- `error_code` is `ACTION_FAILED`.
- `message` and `error` are both the service description above.
- `exit_code` and `exitCode` are `1`.

Standard error receives `[ERROR] ServiceError ACTION_FAILED`. The process exits `1`.

An MCP tool failure stays inside a JSON-RPC result. The server writes one compact JSON object, keys sorted, and ends the line with a line feed. `jsonrpc` is `2.0`. `id` is the request id. `result.isError` is true. `result.content` is one text item, and that text is the payload below, also compact with sorted keys:

- `ok` false.
- `error.code` `ACTION_FAILED`.
- `error.message` set to the service description.
- `error_code` `ACTION_FAILED`.
- `message` set to the same description.

This failure does not add `uncertain_outcome` or `retryable`. The server records a `toolFailed` audit event whose error code is `ACTION_FAILED`, and it keeps reading the next line.

The same ticket is already `consumed`. Another retry of that ticket id is `TICKET_ALREADY_CONSUMED`.

`DesktopServiceConfiguration.default` leaves `requireApprovalForMutations` false, so `setValue`, `focus`, `type`, and `press` call the driver on that same turn and throw the same service error. The `corridor` binary and `corridor mcp` pass true, in `main.swift`, `MCPServer.swift`, and `CLIRunner`. Those launches write on the approved retry.

## Other failures from these actions

A click whose element has neither `AXPress` nor `AXConfirm` throws `DriverError.unsupportedInputMode`. The service reports that as `INTERNAL_ERROR`, and the message text starts with `UNSUPPORTED_INPUT_MODE:`.

`UnverifiedAccessibilityDriver` throws `DriverError.unverifiedPlatform`. The service reports that as `INTERNAL_ERROR`, and the message text starts with `UNVERIFIED:`.

`MockAccessibilityDriver` returns a confirmed result from these methods, or throws `DriverError.elementNotFound` or `DriverError.targetVerificationFailed`.

`ActionBridge` returns `ActionError.actionFailed`. Its description is `Action execution failed: <reason>`. No source file in this tree calls `ActionBridge`.

See [Errors](errors.md), [Set-value](set-value.md), [Focus](focus.md), and [Type and set-value](type.md).
