# Menu bar and status items

People read **LaconIQ Corridor**.

The menu bar and status items have no branch of their own in `listWindows` or in a snapshot walk. A Swift search of this tree finds no `menu bar`, `status item`, `AXMenuBar`, or `NSStatusItem`. Each one is kept or left out by the checks that already apply to every window and every element.

`main.swift` picks one driver for both commands. `--mock` uses `MockAccessibilityDriver`. A macOS build uses `MacOSAccessibilityDriver`. Any other system uses `UnverifiedAccessibilityDriver`.

## list-windows

`corridor list-windows` is handled in `Sources/LaconiqCore/CLI/CLIRunner.swift`. It calls `DesktopService.listWindows()` and prints the array under `windows`. Help text: `List on-screen windows with title, PID, and bounds`.

`desktop_list_windows` in `Sources/LaconiqCore/Protocol/MCPServerEngine.swift` calls the same method and returns the array under `data.windows`. The tool description in `Sources/LaconiqCore/Protocol/ToolRegistry.swift` is: `List on-screen windows at layer 0 that are at least 10 points wide and tall, with title, owner name, PID, and bounds.`

`DesktopService.listWindows()` in `Sources/LaconiqCore/Service/DesktopService.swift` returns `driver.listWindows()`. A `DriverError` becomes a `ServiceError`. The method adds no second filter.

### macOS

`MacOSAccessibilityDriver.listWindows()` calls `AppResolver.listWindows()` in `Sources/LaconiqMacOS/AppResolver.swift`.

The copy is:

```swift
CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
```

`.optionOnScreenOnly` asks for windows that are on screen. `.excludeDesktopElements` leaves desktop elements out of the list Quartz returns. `kCGNullWindowID` asks for every window in that list. When the copy is not an array of dictionaries, the function returns an empty array.

A dictionary stays when every one of these holds:

- `kCGWindowLayer` is an `Int` equal to `0`
- `kCGWindowOwnerPID` is an `Int32`
- `kCGWindowOwnerName` is a `String`
- `kCGWindowBounds` is a dictionary
- `kCGWindowNumber` is an `Int`
- width and height are each at least 10

`X`, `Y`, `Width`, and `Height` are read as `Double`. A missing key is `0`. The size test is `rect.width < 10 || rect.height < 10`. A window that is exactly 10 points wide and 10 points tall stays. Any other layer, a missing layer, or a layer that is not an `Int` is skipped. A missing width or height becomes `0` and fails the same size test.

That keep decision compares no name and no role with a menu bar or a status item. A menu bar dictionary and a status item dictionary stay or go by those list options, the layer, the five fields, and the size test.

After a dictionary is kept, an empty Quartz name can be filled from the first non-empty `kAXTitleAttribute` on `kAXWindowsAttribute`, and a title that is still empty becomes the owner name. `isFocused` is stored as `false`. That pass records the row. It appends nothing.

### Mock

`MockAccessibilityDriver.listWindows()` appends `toWindowInfo` for every window on every in-memory app. `toWindowInfo` copies `id`, `title`, the app name, `pid`, `bounds`, and `isFocused`, and sets `isAccessible` to true. Layer and size stay as stored.

The seed stores three windows:

| Id | App |
| --- | --- |
| `win_1` | MockEditor |
| `win-1002-1` | MockTerminal |
| `win-1003-1` | MockSettings |

The roles written in that seed are `AXWindow`, `AXButton`, `AXToolbar`, `AXTextField`, `AXStaticText`, and `AXGroup`. The password field's subrole is `AXSecureTextField`. MockEditor and MockSettings store an `AXWindow` root. MockTerminal stores an `AXGroup` root titled TerminalView. A window later stored on an in-memory app is listed with the others. The method applies no title test and no role test.

### Other systems

`UnverifiedAccessibilityDriver.listWindows()` throws `DriverError.unverifiedPlatform`.

Each of those throws ends the call before a window array exists. The menu bar and status items have no row on that path, on the same terms as every other window.

## Snapshot

`corridor snapshot` builds `SnapshotOptions` from `--skeleton` or `--interactive-only`, from `--depth` or `--max-depth`, and from `--window` / `-w`. A missing depth is 12. The command calls `DesktopService.snapshot(app:options:sessionId:)`.

`desktop_snapshot` uses the same service method. Depth comes from `max_depth` or `maxDepth`, default 12. The element budget comes from `max_elements` or `maxElements`, default 1000. `window` becomes `targetWindowId`. `skeleton` defaults to false.

`DesktopService.snapshot` resolves the app, calls `driver.captureSnapshot(app:options:)`, and stores locators. Every node the driver returns stays in the stored tree.

### macOS

`MacOSAccessibilityDriver.captureSnapshot` calls `AXElementReader.captureSnapshot` in `Sources/LaconiqMacOS/AXElementReader.swift`.

The reader creates the application element with `AXUIElementCreateApplication`. When `targetWindowId` is set, `findWindowElement` reads `kAXWindowsAttribute` and keeps the window whose `getWindowIdentifier` equals that id. A miss throws `DriverError.windowNotFound`. The walk starts at that window. When `targetWindowId` is absent, the walk starts at the application element.

`getWindowIdentifier` uses `AXUIElementGetWindow` when that returns an id above 0 (`w-` plus the id). Otherwise a non-empty title becomes `w-title-` plus the title hash. Otherwise the id is `w-default`.

Each step follows `kAXChildrenAttribute`. The attributes read for a node are role, subrole, identifier, description, title, role description, value, enabled, focused, action names, position, and size. Role is stored on the node. It is compared with `AXWindow` when a window id is assigned, and with `AXGroup` or `AXGenericElement` in skeleton pruning. No comparison looks for a menu bar role or a status item role.

A node is built when `depth <= maxDepth` and the element counter is still below `maxElementCount`. `SnapshotOptions` clamps depth into 1 through 50. `maxDepthCap` is 50. The element count is clamped to at least 1. The CLI leaves `maxElementCount` at the default 1000. The reader clamps depth again with `min(max(options.maxDepth, 1), SnapshotOptions.maxDepthCap)`.

Children are read while the counter is still below the budget and the current depth is still below the limit.

Skeleton mode drops a node when depth is greater than 1, actions are empty, children are empty, title is empty, value is empty, and the role is `AXGroup` or `AXGenericElement`. Every other role that reached that point stays.

A menu bar element or a status item element is in the tree when this walk reaches it from the chosen root and the depth, budget, and skeleton checks keep it. With a window id, the root is that one `kAXWindowsAttribute` window, and the walk stays inside it.

### Mock

`MockAccessibilityDriver.captureSnapshot` filters `options.targetWindowId` against the resolved app's windows. With no window id, every stored window of that app is eligible. The tree is `targetWindows.first`. An empty selection throws `windowNotFound` for that id, or for `"default"` when the id was absent.

`traverse` keeps a node when `depth <= options.maxDepth`. That depth is already clamped by `SnapshotOptions`. The mock walk has no element-count stop. Skeleton mode drops a node when depth is greater than 1, actions are empty, children are empty, title is empty, and the role is `AXGroup` or `AXGenericElement`. The walked root is an `AXWindow` for MockEditor and MockSettings, and the `AXGroup` titled TerminalView for MockTerminal. The walker follows the children stored on that root.

### Other systems

`UnverifiedAccessibilityDriver.captureSnapshot` throws `DriverError.unverifiedPlatform`. The call returns no tree, so the menu bar and status items have no node on that path.

## The two results stay separate

A `list-windows` row is whatever `driver.listWindows()` returned. A snapshot node is whatever `driver.captureSnapshot` put in the tree. The two calls build the two results.
