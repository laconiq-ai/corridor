# Click path

People read **LaconIQ Corridor**.

A macOS click follows the integers in `ElementLocator.pathIndices` down the live accessibility tree. Each integer selects one child from that element's `kAXChildrenAttribute` array. The walk is step 6 of `MacOSAccessibilityDriver.verifyElement`. A miss returns `target_not_found` at that index, and `AXPress` is not sent.

```mermaid
flowchart TD
  start[Choose the live root] --> empty{Path empty?}
  empty -->|yes| land[Land on the root]
  empty -->|no| step[Read the next stored index]
  step --> copy[Copy live children]
  copy --> hit{Copy and index succeed?}
  hit -->|no| miss[Return target_not_found]
  hit -->|yes| child[Move to that child]
  child --> more{Indexes left?}
  more -->|yes| step
  more -->|no| land
```

## When a click walks

`corridor click` without a ticket calls `DesktopService.click`. `CLIRunner.execute` builds that service with `requireApprovalForMutations` true. `corridor mcp` in `main.swift` builds a service with the same flag and runs `MCPServerEngine`, whose `desktop_click` handler calls `click` or `executeTicket`. With the flag true, `click` stores an approval ticket and returns `approvalRequired`. That call does not call the driver, so the live path is not walked.

The retry passes the ticket. `CLIRunner` and `MCPServerEngine` call `DesktopService.executeTicket` with expected action `click`. After the ticket is consumed and the target and arguments digests match, `executeTicket` calls `driver.verifyElement` with the locator stored on the ticket. For action `click` it then calls `driver.performClick` with that same locator.

`MacOSAccessibilityDriver.performClick` calls `verifyElement` again, then resolves the ref and hands the element to `AXActionExecutor.performClick`. A click that reaches the press has walked `pathIndices` twice. The press runs after the second walk returns verified. The press messages are in [Click](click.md).

`DesktopService.click` has a direct branch when `requireApprovalForMutations` is false. That branch calls `verifyLiveTargetOrThrow`, which calls `verifyElement`, and then calls `performClick`, which calls `verifyElement` again. The command and the MCP server leave the flag true, so a normal click walks on the ticket retry.

Steps 1 through 4 of `verifyElement` can return before the path loop. Those are expiry, PID liveness, process start time and bundle id, an unreadable or empty window list, and a modal covering a different window. The full list is in [Verify](verify.md).

## Where the walk starts

Step 5 reads `locator.rootKind`.

`application` starts at the application element from `AXUIElementCreateApplication(locator.targetPid)`. This check creates that element before it reads windows, and `AXUIElementSetMessagingTimeout` sets a 2 second timeout on it.

`window`, with a stored `windowId`, scans the `kAXWindowsAttribute` array from the start. The root is the first window whose `AXElementReader.getWindowIdentifier` equals that id. A scan that finds none returns status `window_closed` and reason `Target window '<winId>' is closed or inaccessible.` The path loop does not run. The id strings are in [Window id](window-id.md).

`window` with no `windowId` uses `windows.first`. An empty window list has already returned `window_closed` in step 4.

The integers themselves are written by `AXElementReader.walkElement` during the snapshot. How that array is stored is in [Element path](element-path.md).

On a snapshot that starts at the application, the reader resets a child's path when the current element is an `AXWindow` and `currentWindowId` is still nil. That window keeps `rootKind` `application` and the path from the application. Its children store `rootKind` `window` and a path that starts over at `[idx]`. A click on one of those children starts at the matched window and follows only the indexes from that reset. A click on that window starts at the application element and steps along the window's own path.

A snapshot that was asked for one window starts on that window with `currentWindowId` already set. The window stores `rootKind` `window` and path `[]`. A click on it starts at the window. An empty path stays there.

## Each stored index

The loop is the block under `Step 6: Re-traverse Live AX Hierarchy via pathIndices` in `Sources/LaconiqMacOS/MacOSAccessibilityDriver.swift`:

```swift
var currentElement = rootElement
for (depth, idx) in locator.pathIndices.enumerated() {
```

`depth` is the offset in `pathIndices`, starting at 0. `idx` is the integer at that offset.

The body copies `kAXChildrenAttribute` from `currentElement`. When the copy returns `.success`, the value casts to `[AXUIElement]`, and `idx` is at least 0 and less than `children.count`, the next `currentElement` is `children[idx]`. The next stored integer is then read from that child.

An empty `pathIndices` skips the loop. `currentElement` stays the root from step 5.

A window-rooted locator whose `pathIndices` are `[0, 2]` walks like this:

1. Depth 0, index 0. Copy the window's children. Child 0 becomes current.
2. Depth 1, index 2. Copy that child's children. Child 2 becomes current.
3. The loop ends on that element.

Each step copies the live children array. On a verified return, `registerLiveElement` stores `currentElement` under the locator ref. `performClick` reads that entry after its own walk returns.

## A miss along the path

The copy, the cast, and the range check are one guard. Any failure returns immediately. Later indexes are left unread. `RefRegistry.registerLiveElement` is not called on this return, so the registry entry for the ref stays as it was. The status is `target_not_found`. The reason is:

```text
Element path index <idx> at depth <depth> does not exist in live hierarchy (UI shifted).
```

That one sentence covers all four failures:

- `AXUIElementCopyAttributeValue` returns anything other than `.success`
- the copied value does not cast to `[AXUIElement]`
- `idx` is negative
- `idx` is greater than or equal to the number of children

On the `[0, 2]` walk, a second element whose children array has only indexes 0 and 1 misses at depth 1, index 2. The reason is `Element path index 2 at depth 1 does not exist in live hierarchy (UI shifted).`

`performClick` turns any unverified outcome into `DriverError.targetVerificationFailed` carrying that reason. It does not resolve the ref, and it does not call `AXActionExecutor.performClick`. `AXPress` and `AXConfirm` stay unsent.

On a ticket retry, the first walk is the `verifyElement` call inside `executeTicket`. `consumeTicket` has already written status `consumed`. A miss then calls `approvalStore.invalidateTicket` with the reason string. That write sets status `invalidated`, stores the reason as `invalidationReason`, and copies the reason into `rejectionReason`. The call is `try?`, so a failed write leaves the ticket `consumed`. Either way `executeTicket` throws `ServiceError.targetVerificationFailed`. The status on that error is the raw value `target_not_found`. `ServiceError.errorDescription` is:

```text
TARGET_VERIFICATION_FAILED: Live UI element failed verification (status: target_not_found): Element path index <idx> at depth <depth> does not exist in live hierarchy (UI shifted). Next: capture a fresh snapshot, then retry the action.
```

`exitCode` is 3. The command prints that code and message and returns 3. `desktop_click` returns `isError` true, with `error.code` and `error_code` set to `TARGET_VERIFICATION_FAILED` and `message` set to the same description. `performClick` has not run.

When the first walk matches and the second walk misses, the ticket is already consumed. `performClick` throws `DriverError.targetVerificationFailed`. `executeTicket` maps that with `ServiceError.from(driverError:)`. The path sentence stays in the reason. The status string on this second failure is `target_verification_failed`, and the description uses that status in the same `TARGET_VERIFICATION_FAILED` sentence. The exit code is still 3. This catch does not invalidate the ticket again.

A direct click, with approval off, reports the first miss from `verifyLiveTargetOrThrow` with status `target_not_found`. A miss on the walk inside `performClick` uses status `target_verification_failed`, through the same driver mapping.

## After the last index

The element the walk landed on is compared with the stored role, and with the stored subrole, identifier, and title hash when those fields are present. A mismatch returns `target_changed`. That outcome is unverified, so `performClick` skips the press. The comparison is step 7 in [Verify](verify.md).

A match calls `RefRegistry.shared.registerLiveElement` with the locator ref and `currentElement`, then returns `VerificationOutcome.match`. The status is `verified`. The reason is `Target verified successfully matching locator digest.` The digest argument is `locator.canonicalTargetString`.

`performClick` resolves that ref from `RefRegistry` and passes the element to `AXActionExecutor.performClick`.

`--mock` walks `MockAccessibilityDriver`'s in-memory tree in `findNode`. Another platform uses `UnverifiedAccessibilityDriver`, whose `performClick` throws `UNVERIFIED`. The live child-index loop above is the macOS driver.
