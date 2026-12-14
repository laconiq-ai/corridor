# Root kind

People read **LaconIQ Corridor**.

`ElementLocator.rootKind` holds `application` or `window`. Those strings are the raw values of `ElementRootKind` in `Sources/LaconiqCore/Driver/DriverTypes.swift`. The property is non-optional, so a locator always holds one of the two cases.

The initializer and the decoder each apply one rule. The macOS snapshot walk passes a case into the initializer. The mock snapshot walk and the press approval locator omit the argument and take the initializer's window-id rule. `withExpiresAt` copies the case already stored.

## Initializer

`ElementLocator.init` in `Sources/LaconiqCore/Driver/DriverTypes.swift` defaults the `rootKind` argument to nil.

```swift
self.rootKind = rootKind ?? (windowId != nil ? .window : .application)
```

A non-nil argument is stored as given. A nil argument stores `window` when `windowId` is a string, and `application` when `windowId` is nil. The empty string is a string, so that call stores `window`.

## Decoder

`ElementLocator.init(from:)` reads `rootKind` with `decodeIfPresent`.

```swift
self.rootKind = decodedRoot ?? (self.windowId != nil ? .window : .application)
```

The strings `application` and `window` become those cases. When the key is present, the decoded case is the stored case. A file can pair `application` with a `windowId` string, and a file can pair `window` with no `windowId`.

A missing key or a JSON null makes `decodedRoot` nil. The decoder then stores `window` when `windowId` is a string and `application` when `windowId` is missing or null. A `windowId` of `""` is a string, so a missing `rootKind` stores `window`.

Any other `rootKind` string throws from the decoder, and that call stores no locator. Ticket loads go through `ApprovalTicket.init(from:)`, used by `ApprovalStore.getTicket`, `readTicket`, `listTickets`, and `purgeExpiredTickets`. Session loads go through `ReferenceStore.readSessionRecord`, which decodes a `SessionRecord` and therefore each `ElementLocator` in `locators`.

## macOS snapshot

`AXElementReader.walkElement` in `Sources/LaconiqMacOS/AXElementReader.swift` is the call that passes `rootKind`. It sets `effectiveRootKind` and passes that value. The initializer stores it.

The local `windowId` starts as the `currentWindowId` argument. When `role` is `AXWindow` and that local value is nil, the local value becomes `getWindowIdentifier(element)`. `getWindowIdentifier` returns a string in every case:

- `w-` plus the `CGWindowID` when `AXUIElementGetWindow` is `.success` and the id is greater than 0
- `w-title-` plus the 16-hex value from `computeTitleHash`, when `kAXTitleAttribute` is a non-empty string, using `unknown` when that hash call returns nil
- `w-default` for every remaining window

The choice is:

```swift
if windowId != nil && (role != "AXWindow" || currentWindowId != nil) {
    effectiveRootKind = .window
} else if role == "AXWindow" && currentWindowId != nil {
    effectiveRootKind = .window
} else {
    effectiveRootKind = .application
}
```

The first branch stores `window` when the local window id is a string and either the role differs from `AXWindow` or this call was entered with `currentWindowId` already set.

An `AXWindow` entered with `currentWindowId` already set matches that first condition, because the local `windowId` begins as `currentWindowId`. The first branch stores `window`. The second branch assigns `window` for those same inputs.

The `else` branch stores `application`.

An element entered with `currentWindowId` nil, whose role is not `AXWindow`, keeps a nil local window id. A missing `kAXRoleAttribute` becomes the role `AXUnknown`, and that element takes this branch. The locator's `rootKind` is `application`.

An `AXWindow` entered with `currentWindowId` nil receives a string from `getWindowIdentifier` and takes the `else` branch, because the role is `AXWindow` and `currentWindowId` is nil. The locator stores that string on `windowId` and stores `application` on `rootKind`.

`walkElement` calls itself for each child with `currentWindowId` set to that local window id. A child of this `AXWindow` that passes the depth and element-count guards is entered with the identifier already set, and that call stores `window`. A nested `AXWindow` keeps the outer identifier, because the replacement runs only while the local id is nil, and the first branch stores `window`.

`AXElementReader.captureSnapshot` chooses the first call.

A nil `options.targetWindowId` walks the application element from `AXUIElementCreateApplication(app.pid)` with `currentWindowId` nil. The comment above the assignment also names a focused or main window. The statements keep the application element. That application node stores `application`. Each `AXWindow` reached while `currentWindowId` is still nil stores `application` together with its identifier string. Each recorded descendant of that window stores `window`.

A non-nil `options.targetWindowId` calls `findWindowElement`. The window whose `getWindowIdentifier` equals that string becomes the root, and `currentWindowId` is the requested string. The window and each recorded descendant are entered with `currentWindowId` set, so each stores `window`. A requested id that matches no window throws `DriverError.windowNotFound` before `walkElement`. None of the identifier forms equal `""`, so an empty `targetWindowId` throws `windowNotFound`.

`MacOSAccessibilityDriver.captureSnapshot` passes `options` through to `AXElementReader.captureSnapshot` and keeps the locators that walk returned. `DesktopService.snapshot` and `DesktopService.selfHealLocator` call the driver. `selfHealLocator` passes `SnapshotOptions(maxDepth: 35, targetWindowId: windowId)` after it has required a non-nil `locator.windowId`. On this walk the locator it returns stores `window`.

The window-rooted start is also described in [Snapshot window root](window-root.md). The identifier strings are described in [Window id](window-id.md).

## Mock snapshot

`MockAccessibilityDriver.captureSnapshot` builds each locator in `traverse` and omits `rootKind`. `traverse` receives `windowId: primaryWindow.id`. That id is a `String`. The root call and every child call pass the same id. The initializer stores `window` on every locator this walk appends.

`primaryWindow` is the first window in `targetApp.windows` whose `id` equals `options.targetWindowId` when that option is set, and the first window stored on the app when the option is nil. An empty list throws `DriverError.windowNotFound` before `traverse`. The id in that error is `options.targetWindowId` when the option was set, and the string `default` when it was nil.

`DesktopService.selfHealLocator` calls `driver.captureSnapshot` with `SnapshotOptions(maxDepth: 35, targetWindowId: windowId)`. When the driver is `MockAccessibilityDriver`, the locator it returns is one of these `window` locators, once the candidate filter has kept exactly one.

## Press

`DesktopService.press` builds one locator when `configuration.requireApprovalForMutations` is true. That call is reached after `assertSessionNotUnderTakeover` returns, `parseKeyComboSafe` returns, `keyCombo.isDestructive` is false, `app` is a non-empty string, `allowPhysicalKeyboard` is true, and `resolveApplication` returns. A non-empty window id has either matched a window of that app or was never passed. A session whose control state is `humanTakeover` throws `ServiceError.humanTakeoverActive` before this locator exists. The call omits `rootKind`. The role it passes is `AXApplication`. `DesktopService` builds the locator before any driver press.

The window argument is `targetWin?.id ?? windowId`.

- A nil window argument leaves `targetWin` nil. The stored `windowId` is nil. `rootKind` is `application`.
- An empty string skips the lookup in `if let winId = windowId, !winId.isEmpty`. The stored `windowId` is `""`. `rootKind` is `window`.
- A non-empty id that equals `WindowInfo.id` for a window whose `pid` equals the resolved app stores that `id`. `rootKind` is `window`.
- A non-empty id that matches no such window throws `ServiceError.windowNotFound` before the locator exists.

`Sources/laconiq-corridor/main.swift` and `MCPServer.init` build `DesktopService` with `requireApprovalForMutations: true`. `CLIRunner` does the same when it constructs the service. `DesktopServiceConfiguration.default` and the initializer default leave the flag false. `DesktopServiceConfiguration.agentPilot` sets it true. With the flag false, `press` calls `driver.performPress` and builds no locator.

The rest of this locator is described in [Press locator](press-locator.md).

## Copies

`ElementLocator.withExpiresAt` passes the current `rootKind` into a new `ElementLocator`. The new value is the case already stored.

`ApprovalStore.createTicket` stores `locator.withExpiresAt(max(locator.expiresAt, ticketExpiresAt))` on the ticket. The ticket's `rootKind` is the case on the locator passed in.

`ReferenceStore.extendLocatorLifetime` sets `record.locators[refId]` to `existing.withExpiresAt(heldUntil)`. The case stays the one loaded from the session file.

## Other capture methods

On any system other than macOS, `UnverifiedAccessibilityDriver.captureSnapshot` in `Sources/LaconiqCore/Driver/CrossPlatformStubs.swift` throws `DriverError.unverifiedPlatform` before a walk. `DesktopService.selfHealLocator` calls `captureSnapshot`, so that driver throws before a healed locator exists.

## Verification

`MacOSAccessibilityDriver.verifyElement` switches on the stored case after the window list is loaded. `window` starts the path walk at the window whose `getWindowIdentifier` equals `locator.windowId`. A nil `windowId` on a `window` locator starts at `windows.first`. A `windowId` that matches no open window returns status `windowClosed` before the path walk. `application` starts the path walk at the application element from `AXUIElementCreateApplication(locator.targetPid)`. The path walk is described in [Element path](element-path.md).

`MockAccessibilityDriver.verifyElement` leaves `rootKind` unread. It walks `pathIndices` from a window of the target pid, and a stored `windowId` skips windows whose `id` differs.
