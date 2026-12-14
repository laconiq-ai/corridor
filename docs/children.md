# Snapshot child walk

People read **LaconIQ Corridor**.

On macOS, a snapshot reads children in `AXElementReader.walkElement` (`Sources/LaconiqMacOS/AXElementReader.swift`). `MacOSAccessibilityDriver.captureSnapshot` calls that reader. Descent stops on depth and on element count. The numbers below are the ones already in the code.

## Depth

The reader sets `effectiveMaxDepth` to `min(max(options.maxDepth, 1), SnapshotOptions.maxDepthCap)`. `SnapshotOptions.maxDepthCap` in `Sources/LaconiqCore/Driver/DriverTypes.swift` is 50. `SnapshotOptions` stores `min(max(maxDepth, 1), maxDepthCap)` before the reader runs, so a built option is from 1 through 50. The reader applies that clamp again and walks with the result.

The root call uses depth 0. `walkElement` returns nil when `depth` is greater than `maxDepth`. That return happens before the counter increments, and children are not read.

`kAXChildrenAttribute` is copied only when `depth` is still below `maxDepth` and the element counter is still below `maxElements`. Each child is visited at `depth + 1`.

A node at the depth limit is kept when the counter still has room. Its children are not read. At the cap, a node at depth 50 is kept and the walk stops under it. A request above 50 is walked at 50. A request below 1 is walked at 1.

`corridor snapshot` in `Sources/LaconiqCore/CLI/CLIRunner.swift` passes `maxDepth ?? 12`. `desktop_snapshot` in `Sources/LaconiqCore/Protocol/MCPServerEngine.swift` reads `max_depth`, then `maxDepth`, and otherwise uses 12. `AccessibilityBridge.captureSnapshot` defaults `maxDepth` to 12. `DesktopService.selfHealLocator` passes 35. Each value is clamped into 1 through 50, and the same child checks apply.

The `desktop_snapshot` schema in `Sources/LaconiqCore/Protocol/ToolRegistry.swift` sets `max_depth` minimum to 1 and maximum to `SnapshotOptions.maxDepthCap`.

## Element count

The counter starts at 0. The reader uses `options.maxElementCount` as `maxElements`.

`walkElement` returns nil when `counter` is already at `maxElements`. That return happens before the counter increments, and children are not read.

A node that passes both guards increments `counter` before its children are considered. Children are copied only when `counter` is still below `maxElements`. In the sibling loop, `counter >= maxElements` breaks, so later siblings in that children array are left unvisited.

The node that brings the counter up to `maxElements` is kept. Its children are not walked. Siblings after it are not walked. The budget counts the root.

`SnapshotOptions` defaults `maxElementCount` to 1000 and stores `max(maxElementCount, 1)`. A count below 1 is stored as 1. A count of 1 or more is stored as given, including a count above 1000.

`corridor snapshot` leaves the count off, so the initializer default applies and the walk stops at 1000. `desktop_snapshot` reads `max_elements`, then `maxElements`, and otherwise uses 1000. The handler passes that integer to `SnapshotOptions`. The tool schema lists 1000 as the maximum of `max_elements`. The walk stops at the count `SnapshotOptions` stored. `AccessibilityBridge.captureSnapshot` and `selfHealLocator` leave the count off, so those walks stop at 1000. The self-heal capture still uses depth 35.

## No children left

When depth and the element count still allow descent, a missing `kAXChildrenAttribute` leaves that node with no children. An empty array does the same. The sibling loop ends on the last child that still fits the count.

## Skeleton

With `skeleton` set, the reader can drop an `AXGroup` or `AXGenericElement` after that node's children have been considered. The drop requires depth greater than 1, no actions, no kept children, and an empty title and value. The counter already includes the dropped node, so it still counts toward `maxElements`. Later siblings are still visited until the counter reaches `maxElements` or the children array ends.

## Mock and other platforms

`MockAccessibilityDriver.captureSnapshot` returns nil when `depth` is greater than `options.maxDepth`. A kept mock node then walks every child. The mock counter does not gate that loop, so element count leaves the fixture's children in place. A depth stored by `SnapshotOptions` is already at most 50.

`UnverifiedAccessibilityDriver.captureSnapshot`, used on systems other than macOS, throws `unverifiedPlatform` and does not walk children.
