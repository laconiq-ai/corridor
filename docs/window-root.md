# Snapshot window root

People read **LaconIQ Corridor**.

On macOS, a snapshot walk starts at a requested window when `SnapshotOptions.targetWindowId` is a string and `AXElementReader.findWindowElement` returns that window. `AXElementReader.captureSnapshot` in `Sources/LaconiqMacOS/AXElementReader.swift` then calls `walkElement` on that window. `MacOSAccessibilityDriver.captureSnapshot` passes the same `SnapshotOptions` through to the reader.

## The choice

`captureSnapshot` creates the application element with `AXUIElementCreateApplication(app.pid)`. It sets the accessibility messaging timeout on that element to 2.0 seconds, and it sets `AXEnhancedUserInterface` and `AXManualAccessibility` there. It then assigns `rootElementToWalk` to the application element and `initialWindowId` to nil.

A non-nil `options.targetWindowId` calls `findWindowElement` with that string. The window it returns becomes `rootElementToWalk`, and `initialWindowId` becomes the requested string. `walkElement` receives that window, `currentWindowId` equal to `initialWindowId`, `path` equal to `[]`, and `depth` equal to 0.

A nil `options.targetWindowId` leaves `rootElementToWalk` as the application element and `initialWindowId` as nil. The comment above the assignment also names a focused or main window. The statements that follow keep the application element.

## Finding the window

`findWindowElement` copies `kAXWindowsAttribute` from the application element with `copyAttribute`. `copyAttribute` returns nil unless `AXUIElementCopyAttributeValue` is `.success` and the value casts to the requested type. A nil copy makes `findWindowElement` return nil.

Each window is tested with `getWindowIdentifier(win) == targetWindowId`. The first equal string is the window the walk starts on. Later windows in the attribute array stay unread. `getWindowIdentifier` returns one of these strings:

- `w-` plus the `CGWindowID` when `AXUIElementGetWindow` is `.success` and the id is greater than 0
- `w-title-` plus the 16-hex value from `computeTitleHash`, when `kAXTitleAttribute` is a non-empty string, using `unknown` when that hash call returns nil
- `w-default` for every remaining window

A nil result throws `DriverError.windowNotFound(windowId: targetWinId)` before `walkElement` runs. `DesktopService.snapshot` maps that error with `ServiceError.from(driverError:)`, which returns `ServiceError.windowNotFound`. The service text is `WINDOW_NOT_FOUND` and includes the same id. An empty string is a non-nil `targetWindowId`. None of the identifier forms above equal `""`, so that request throws `windowNotFound`.

The strings `getWindowIdentifier` builds are also described in [docs/window-id.md](window-id.md).

## What that walk records

`SnapshotResult.tree` is the `UIElementNode` for the requested window. The element counter starts at 0 and increments on that window, so its ref id is `@` plus the snapshot id plus `:e1`.

`currentWindowId` is already the requested string, so the local `windowId` is set before the role is considered. The assignment that replaces a nil window id with `getWindowIdentifier` runs only for role `AXWindow` while that local id is still nil. The requested string therefore stays on the window node and is passed into every descendant as `currentWindowId`. A nested `AXWindow` keeps the requested string.

`rootKind` is `.window` when the local window id is non-nil and either the role differs from `AXWindow` or `currentWindowId` is non-nil. This walk enters every node with the requested id in `currentWindowId`, so the window element and its descendants store `rootKind` `.window`.

The window's `pathIndices` are `[]`. Each child path is `path + [idx]`. The branch that sets a child path to `[idx]` alone runs when the parent role is `AXWindow` and `currentWindowId` is nil. This walk's `currentWindowId` is the requested id, so index 0 under the window is stored as `[0]`.

Depth and element count use the same guards as any other call to `walkElement`, measured from this root. The window is depth 0. Those stops are described in [docs/children.md](children.md). The order of the kept nodes is described in [docs/walk-order.md](walk-order.md).

## When the application is the root

A nil `targetWindowId` calls `walkElement` on the application element with `currentWindowId` nil and `path` `[]`. That application node stores a nil window id and `rootKind` `.application`.

An `AXWindow` reached while `currentWindowId` is still nil stores `getWindowIdentifier` on the locator. Its `rootKind` is `.application`: the local window id is now non-nil, the role is `AXWindow`, and `currentWindowId` is still nil, so both `.window` conditions fail. Children of that window are entered with `currentWindowId` set to the identifier just chosen, and those descendants store `rootKind` `.window`. The child-path branch sets each direct child to `[idx]`. The window node's own path remains the path accumulated from the application element.

## Callers that supply the id

The snapshot command in `Sources/LaconiqCore/CLI/CLIRunner.swift` reads `--window` and `-w` with `extractOption`. That string becomes `SnapshotOptions.targetWindowId`. `extractOption` returns nil when the option is absent or when `--window` or `-w` has no following value, and the walk then starts at the application element. `--window=` and `-w=` pass the characters after `=`, including an empty string, and that empty string is the requested id.

`desktop_snapshot` in `Sources/LaconiqCore/Protocol/MCPServerEngine.swift` sets `targetWindowId` from `args["window"] as? String`. A missing `window` key leaves it nil. A `window` value whose type is something other than `String` leaves it nil. The key `windowId` is unread on this tool. The `desktop_snapshot` schema in `Sources/LaconiqCore/Protocol/ToolRegistry.swift` lists `app`, `skeleton`, `max_depth`, `max_elements`, and `session_id`, and it sets `additionalProperties` to false. `handleToolsCall` passes `params["arguments"]` into `dispatchToolExecution` and does not read that schema, so a string `window` argument still reaches `SnapshotOptions`.

`DesktopService.snapshot` forwards `options` to `driver.captureSnapshot`. The one-argument `snapshot(app:)` uses `SnapshotOptions.default`, and that value's `targetWindowId` is nil.

`DesktopService.selfHealLocator` returns before capture when `locator.windowId` is nil, throwing `ServiceError.targetVerificationFailed`. A stored window id calls `driver.captureSnapshot` with `SnapshotOptions(maxDepth: 35, targetWindowId: windowId)`. On macOS that call is the window-rooted walk above. This path calls the driver directly.

`AccessibilityBridge.captureSnapshot` builds `SnapshotOptions` with `skeleton`, `maxDepth`, and `includeBounds: true`. `targetWindowId` remains the initializer default, nil, so that walk starts at the application element.

## Mock

`MockAccessibilityDriver.captureSnapshot` walks `primaryWindow.rootElement`. The mock root is that window element.

When `options.targetWindowId` is set, the candidate list is `targetApp.windows` filtered by `MockWindow.id == windowId`, and the walk starts at the first window that remains. An empty filter throws `DriverError.windowNotFound` with the requested id from the guard ahead of `traverse`.

When `options.targetWindowId` is nil, the candidate list is every window stored on the app, and the walk starts at the first of those windows. An app whose window list is empty throws `windowNotFound` with the id `default`.

The mock locator passes `primaryWindow.id` and omits `rootKind`. `ElementLocator` then sets `rootKind` to `.window` because that window id is non-nil. The root path is `[]`, and each child appends its index.

## Other systems

On any system other than macOS, `UnverifiedAccessibilityDriver.captureSnapshot` in `Sources/LaconiqCore/Driver/CrossPlatformStubs.swift` throws `DriverError.unverifiedPlatform` before a walk.
