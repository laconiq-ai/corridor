# Element miss

People read **LaconIQ Corridor**.

Three error enums in this tree define an `elementNotFound` case: `ServiceError.elementNotFound(refId:)` in [`Sources/LaconiqCore/Service/ServiceTypes.swift`](../Sources/LaconiqCore/Service/ServiceTypes.swift), `DriverError.elementNotFound(refId:)` in [`Sources/LaconiqCore/Driver/CrossPlatformStubs.swift`](../Sources/LaconiqCore/Driver/CrossPlatformStubs.swift), and `ActionError.elementNotFound(_)` in [`Sources/LaconiqMacOS/ActionBridge.swift`](../Sources/LaconiqMacOS/ActionBridge.swift). When a `ServiceError` or `DriverError` miss leaves the service, the error code is `ELEMENT_NOT_FOUND` and a terminal command exits `3`.

## Missing locator before an action

`DesktopService.resolveLocator(refId:sessionId:)` in [`Sources/LaconiqCore/Service/DesktopService.swift`](../Sources/LaconiqCore/Service/DesktopService.swift) loads the stored `ElementLocator` from `ReferenceStore.getLocator(refId:sessionId:)` using `sessionId ?? configuration.defaultSessionId`. That default session id is `default`.

`resolveLocator` throws `ServiceError.elementNotFound(refId: refId)` in two places:

1. `getLocator` throws `ReferenceStoreError.sessionNotFound` or `ReferenceStoreError.locatorNotFound`. (`ServiceError.from(refStoreError:)` also maps `.locatorNotFound(let ref, _)` to `.elementNotFound(refId: ref)`.)
2. `getLocator` returns `nil`, which happens when the requested session file exists and is unexpired and `session.locators[refId]` is absent. See [Ref lookup](ref-lookup.md) and [Wrong session](wrong-session.md).

Other `ReferenceStoreError` cases keep their own service codes instead of becoming `ELEMENT_NOT_FOUND`: an expired session maps to `SESSION_EXPIRED`, and an expired locator maps to `LOCATOR_EXPIRED`. Both still exit `3`.

`click`, `setValue`, `focus`, and `type` on `DesktopService` call `resolveLocator` after `assertSessionNotUnderTakeover` and before `requireApprovalForMutations` (and before the `allowPhysicalKeyboard` check on `type`). A missing ref therefore throws `ELEMENT_NOT_FOUND` before any approval ticket is created.

`CLIRunner.dispatchCommand` in [`Sources/LaconiqCore/CLI/CLIRunner.swift`](../Sources/LaconiqCore/CLI/CLIRunner.swift) runs an earlier lookup on `corridor type` when no `--approval-ticket` (or `-t`) was passed and `service` is a `DesktopService`. That branch calls `ds.referenceStore.getLocator(refId: refId, sessionId: effectiveSession)` directly:

- When `getLocator` returns `nil` (the session file exists and is unexpired, and the ref is absent), `CLIRunner` throws `ServiceError.elementNotFound(refId: refId)`.
- When the session file itself is missing on that `type` branch, `getLocator` throws `ReferenceStoreError.sessionNotFound`, which reaches the `ReferenceStoreError` catch block in `CLIRunner` and prints `SESSION_NOT_FOUND` (exit `3`) rather than `ELEMENT_NOT_FOUND`. `click`, `set-value`, and `focus` go through `DesktopService.resolveLocator`, which turns `sessionNotFound` into `ELEMENT_NOT_FOUND`.

## Driver `elementNotFound` during execution

### macOS driver

In [`Sources/LaconiqMacOS/MacOSAccessibilityDriver.swift`](../Sources/LaconiqMacOS/MacOSAccessibilityDriver.swift), `performClick`, `performSetValue`, `performFocus`, and `performType` each run `verifyElement(locator:)` before looking up the live `AXUIElement` (on `performType`, `allowPhysicalKeyboard` is checked first).

- When `verifyElement` fails — including when a child index in `locator.pathIndices` is missing from the live accessibility hierarchy — `verifyElement` returns a non-verified `VerificationOutcome` and the action throws `DriverError.targetVerificationFailed(reason: outcome.reason)` (`TARGET_VERIFICATION_FAILED`), not `elementNotFound`. That path miss is in [Live path index miss](target-miss.md).
- When `verifyElement` succeeds, step 8 of `verifyElement` stores the walked `AXUIElement` in [`RefRegistry.shared`](../Sources/LaconiqMacOS/RefRegistry.swift) with `registerLiveElement(refId: locator.refId, element: currentElement)`. The action method then calls `RefRegistry.shared.resolve(refId: locator.refId)`. If `resolve` returns `nil` (for example, if another call replaced or cleared `RefRegistry.shared` between step 8 and `resolve`), the method throws `DriverError.elementNotFound(refId: locator.refId)`.

### Mock driver

In [`Sources/LaconiqMock/MockAccessibilityDriver.swift`](../Sources/LaconiqMock/MockAccessibilityDriver.swift), `performClick`, `performSetValue`, `performFocus`, and `performType` also call `verifyElement(locator:)` before acquiring the driver `NSLock`, throwing `DriverError.targetVerificationFailed` when verification fails.

After acquiring `lock`, each of those four methods throws `DriverError.elementNotFound(refId: locator.refId)` when either:

- `apps.first(where: { $0.pid == locator.targetPid })` is `nil`, or
- no window in `app.windows` returns a node from `findNode(root: win.rootElement, path: locator.pathIndices)`.

`performPress` does not look up an element node; a missing app PID there throws `DriverError.applicationNotFound`.

### Service mapping and ticket state

`DesktopService` catches `DriverError` in the direct-execution branches of `click`, `setValue`, `focus`, and `type`, and in step D of `executeTicket`. `ServiceError.from(driverError:)` maps `.elementNotFound(let ref)` to `ServiceError.elementNotFound(refId: ref)`.

In `executeTicket`, step A has already marked the ticket `consumed` and step C (`verifyElement`) has already passed before step D calls the driver. Unlike a failure in step C, a `DriverError.elementNotFound` thrown in step D leaves the ticket status as `consumed` rather than rewriting it to `invalidated`.

## `ActionBridge` and `ActionError.elementNotFound`

[`Sources/LaconiqMacOS/ActionBridge.swift`](../Sources/LaconiqMacOS/ActionBridge.swift) declares `ActionError.elementNotFound(String)` with the description:

`Element with reference ID '<refId>' not found. UI may have shifted; capture a fresh snapshot.`

`ActionBridge.click`, `setValue`, `type`, and `focus` return `.failure(.elementNotFound(refId))` when `RefRegistry.shared.resolve(refId: refId)` returns `nil` (`type` checks `AXActionExecutor.shared.allowPhysicalKeyboard` first). Nothing in this tree calls those `ActionBridge` methods; see [Action bridge](action-bridge.md).

## `verify` and `desktop_verify_state`

`DesktopService.verifyState` calls `try? resolveLocator(refId: refId, sessionId: activeSession)` and does not throw when the locator is missing:

- When both `expectedRole` and `expectedValue` are `nil`, it returns `outcome: .confirmed`, `verifiedState: ["status": "absent"]`, and message `Target element '<refId>' confirmed absent from session.`
- When `expectedRole` or `expectedValue` is non-nil, it returns `outcome: .notCompleted`, `verifiedState: ["status": "locator_not_found"]`, and message `Target locator '<refId>' not found in session '<activeSession>'.`

If `resolveLocator` succeeds and `driver.verifyElement` throws an error (such as `DriverError.elementNotFound` from a custom driver), `verifyState` catches the error and returns `outcome: .outcomeUnknown` with `verifiedState["error"]` set to `error.localizedDescription`. Both the `verify` command and `desktop_verify_state` exit `0` / return `isError: false`.

## Caller-facing error text and exit code

`DriverError.elementNotFound` and `ServiceError.elementNotFound` produce the same `errorDescription`:

`ELEMENT_NOT_FOUND: Element with reference ID '<refId>' not found. Next: capture a fresh snapshot, then retry with a new ref.`

`ServiceError.code` is `ELEMENT_NOT_FOUND`, and `ServiceError.exitCode` is `3`.

- **Terminal (`CLIRunner`):** `printJSONError` rewrites only `APP_NOT_FOUND` (see [Missing targets](not-found.md)), so both `code` and `error_code` are `ELEMENT_NOT_FOUND`. `message` and `error` hold the description above, `ok` is `false`, and `exit_code` and `exitCode` are `3`. Standard error receives `[ERROR] ServiceError ELEMENT_NOT_FOUND` (or `[ERROR] DriverError ELEMENT_NOT_FOUND`), and the process exits `3`.
- **MCP (`MCPServerEngine.handleToolsCall`):** In [`Sources/LaconiqCore/Protocol/MCPServerEngine.swift`](../Sources/LaconiqCore/Protocol/MCPServerEngine.swift), the catch block emits `tool.failed` with `errorCode: "ELEMENT_NOT_FOUND"` and returns a tool result with `isError: true`. The JSON text payload has `ok` set to `false`, `error.code` and `error_code` set to `ELEMENT_NOT_FOUND`, and `message` set to the description above.
