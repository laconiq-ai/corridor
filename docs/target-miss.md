# Live path index miss

People read **LaconIQ Corridor**.

On macOS, `MacOSAccessibilityDriver.verifyElement` walks `ElementLocator.pathIndices` through the live accessibility tree. Each integer selects one child from that element's `kAXChildrenAttribute` array. A missing child returns status `target_not_found` and this reason:

```text
Element path index <idx> at depth <depth> does not exist in live hierarchy (UI shifted).
```

The loop is step 6 in [`Sources/LaconiqMacOS/MacOSAccessibilityDriver.swift`](../Sources/LaconiqMacOS/MacOSAccessibilityDriver.swift):

```swift
var currentElement = rootElement
for (depth, idx) in locator.pathIndices.enumerated() {
    var childVal: CFTypeRef?
    guard AXUIElementCopyAttributeValue(currentElement, kAXChildrenAttribute as CFString, &childVal) == .success,
          let children = childVal as? [AXUIElement],
          idx >= 0 && idx < children.count else {
        return VerificationOutcome(
            status: .targetNotFound,
            refId: locator.refId,
            reason: "Element path index \(idx) at depth \(depth) does not exist in live hierarchy (UI shifted)."
        )
    }
    currentElement = children[idx]
}
```

`depth` is the offset in `pathIndices`, starting at 0. `idx` is the integer at that offset. One sentence covers every failed guard: the children copy returns anything other than `.success`, the value does not cast to `[AXUIElement]`, `idx` is negative, or `idx` is past the last child. Later indexes stay unread. `RefRegistry.registerLiveElement` runs after the loop, on the verified return, so this return leaves the registry entry as it was.

An empty `pathIndices` skips the loop. The walk stays on the root chosen in step 5. The root choice and a full click walk are in [Click path](click-path.md). The checks before this loop are in [Verify](verify.md).

## The service error

The status raw value is `target_not_found`. `isVerified` is false for that status.

`DesktopService.executeTicket` calls `verifyElement` after `consumeTicket` when the ticket action is click, set-value, focus, or type. An unverified outcome throws `ServiceError.targetVerificationFailed` with `reason` set to the path sentence and `status` set to `verificationOutcome.status.rawValue`.

`ServiceError.errorDescription` for that case is:

```text
TARGET_VERIFICATION_FAILED: Live UI element failed verification (status: target_not_found): Element path index <idx> at depth <depth> does not exist in live hierarchy (UI shifted). Next: capture a fresh snapshot, then retry the action.
```

The period at the end of the path sentence stays. One space separates it from `Next:`. `code` is `TARGET_VERIFICATION_FAILED`. `exitCode` is `3`.

`consumeTicket` has already written status `consumed`. The miss then calls `approvalStore.invalidateTicket` with the path sentence alone. That write sets status `invalidated`, stores the sentence as `metadata.invalidationReason`, and copies it into `rejectionReason`. The call is `try?`. A failed write leaves the ticket `consumed`. The caller still receives `targetVerificationFailed`.

`performClick`, `performSetValue`, `performFocus`, and `performType` call `verifyElement` again. A miss on that second walk throws `DriverError.targetVerificationFailed` carrying the path sentence. `ServiceError.from(driverError:)` maps it to `targetVerificationFailed` with status `target_verification_failed`. The description keeps the path sentence and prints that status:

```text
TARGET_VERIFICATION_FAILED: Live UI element failed verification (status: target_verification_failed): Element path index <idx> at depth <depth> does not exist in live hierarchy (UI shifted). Next: capture a fresh snapshot, then retry the action.
```

`exitCode` is still `3`. The `DriverError` catch in `executeTicket` throws `ServiceError.from(driverError:)`. The file stays `consumed`. The second walk runs only after the first walk returned verified. A single miss on the ticket retry uses `target_not_found` and throws before `performClick`, `performSetValue`, `performFocus`, or `performType`.

`verifyLiveTargetOrThrow` throws the `target_not_found` form. `click`, `setValue`, `focus`, and `type` call it when `requireApprovalForMutations` is false, and the matching `perform` method can then throw the `target_verification_failed` form. `DesktopServiceConfiguration.default` leaves the flag false. The `corridor` binary and `corridor mcp` pass true, in [`Sources/laconiq-corridor/main.swift`](../Sources/laconiq-corridor/main.swift), [`Sources/laconiq-corridor/MCPServer.swift`](../Sources/laconiq-corridor/MCPServer.swift), and [`Sources/LaconiqCore/CLI/CLIRunner.swift`](../Sources/LaconiqCore/CLI/CLIRunner.swift). Those launches walk the path on the approved retry.

A press ticket leaves this loop unentered. `executeTicket` calls `verifyElement` when the action is click, set-value, focus, or type. `performPress` sends the combo without `verifyElement`.

## CLI exit

`corridor click`, `corridor type`, and `corridor set-value` walk the path when the command includes `--approval-ticket` or `-t`. `CLIRunner` calls `executeTicket`. `corridor focus` reads the ref and `--session` / `-s`. It has no approval-ticket flag. With approval required, that command stores a pending ticket and exits `5`. The focus walk is the `desktop_focus` retry below.

A click, type, set-value, or focus with no ticket stores a pending ticket and returns `approval_required`. The process exits `5`. That call leaves the path loop unentered.

On the miss, `CLIRunner` catches `ServiceError` and calls `printJSONError` with `err.code`, `err.localizedDescription`, and `CLIExitCode(rawValue: err.exitCode)`. Raw value `3` is `CLIExitCode.notFound`. Standard output is one pretty-printed JSON object, keys sorted:

- `ok` is false.
- `code` is `TARGET_VERIFICATION_FAILED`.
- `error_code` is `TARGET_VERIFICATION_FAILED`.
- `message` and `error` are both the service description for the walk that missed.
- `exit_code` and `exitCode` are `3`.

Standard error receives `[ERROR] ServiceError TARGET_VERIFICATION_FAILED`. `execute` returns `3`, and `main.swift` exits with that value.

A later retry of an invalidated ticket reads `metadata.invalidationReason` and throws `TICKET_INVALIDATED`. That code exits `1`. The message is `TICKET_INVALIDATED: Approval ticket '<ticketId>' was invalidated: ` plus the stored path sentence, then ` Next: run the action again to create a new ticket.` A ticket left `consumed` throws `TICKET_ALREADY_CONSUMED` on the next retry. That code exits `1`.

## MCP result

`desktop_click`, `desktop_type`, `desktop_set_value`, and `desktop_focus` call `executeTicket` when the arguments include `approval_ticket` or `approvalTicket`. A miss throws out of the tool handler. `mapServiceError` reads `ServiceError.code` and `localizedDescription`.

The reply stays a JSON-RPC result. `MCPServerEngine.writeStdoutFrame` writes one compact JSON object, keys sorted, and ends the line with a line feed. `jsonrpc` is `2.0`. `id` is the request id. `result.isError` is true. `result.content` is one text item, and that text is the payload below, also compact with sorted keys:

- `ok` is false.
- `error.code` is `TARGET_VERIFICATION_FAILED`.
- `error.message` is the service description for the walk that missed.
- `error_code` is `TARGET_VERIFICATION_FAILED`.
- `message` is that same description.

The handler records a `tool.failed` audit event whose error code is `TARGET_VERIFICATION_FAILED`, then keeps reading the next line.

A call with no ticket returns `status` `approval_required` inside a result whose `isError` is false. The path loop stays unentered. `desktop_press` with a ticket follows the press branch and leaves this loop unentered.

## Verify

`corridor verify` and `desktop_verify_state` call `DesktopService.verifyState`. A path miss stays inside `StateVerificationResult`. The command prints an envelope with `ok` true and exits `0`. The tool result has `isError` false, `ok` true, and `command` `verify_state`.

With `expected_role` and `expected_value` both unset, `outcome` is `confirmed`. The message is `Target element '<ref>' confirmed dismissed (target_not_found).` `verified_state.status` is `target_not_found`.

With either expectation set, `outcome` is `not_completed`. The message is `Target element '<ref>' live verification failed: ` plus the path sentence.

## Mock

`--mock` selects `MockAccessibilityDriver` in `main.swift`. `findNode` returns nil when an index is negative or past the last child. `verifyElement` then returns `target_not_found` with this reason:

```text
Element not found at path <pathIndices>.
```

`<pathIndices>` is the array's description. The service description, the CLI exit `3`, and the MCP result use that reason inside the same `TARGET_VERIFICATION_FAILED` sentence, with status `target_not_found` on the first walk and `target_verification_failed` on the walk inside `performClick`, `performSetValue`, `performFocus`, or `performType`.

See [Errors](errors.md), [Click path](click-path.md), and [Verify](verify.md).
