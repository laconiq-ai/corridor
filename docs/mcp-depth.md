# desktop_snapshot max_depth

LaconIQ Corridor reads `max_depth` on `desktop_snapshot`. The default is 12. The cap is 50. A passed integer is clamped to a value from 1 through 50 before the walk.

## Default

The `desktop_snapshot` case in `Sources/LaconiqCore/Protocol/MCPServerEngine.swift` reads the argument as:

`let maxDepth = (args["max_depth"] as? Int) ?? (args["maxDepth"] as? Int) ?? 12`

The handler uses `max_depth` when that value is an `Int`. It uses `maxDepth` when the first value is not an `Int` and the second value is. When neither value is an `Int`, the depth is 12. A missing key takes that same default. The handler passes the integer to `SnapshotOptions(maxDepth:)`. That initializer also defaults `maxDepth` to 12.

## Cap

`SnapshotOptions.maxDepthCap` in `Sources/LaconiqCore/Driver/DriverTypes.swift` is 50. The comment on that constant says it is the highest depth the accessibility reader walks, and that the schema and the reader share this cap.

`desktop_snapshot` in `Sources/LaconiqCore/Protocol/ToolRegistry.swift` publishes `max_depth` as an integer. The minimum is 1. The maximum is `SnapshotOptions.maxDepthCap`. The property description is `Maximum tree depth to traverse (default 12, cap 50).`

## Clamp

`SnapshotOptions.init` stores `min(max(maxDepth, 1), SnapshotOptions.maxDepthCap)`.

A passed integer below 1 is stored as 1. A passed integer above 50 is stored as 50. A passed integer from 1 through 50 is stored as given. `desktop_snapshot` builds `SnapshotOptions` with the integer from the handler, so the stored depth is already inside that range. `DesktopService.snapshot` forwards those options to the driver.

`AXElementReader.captureSnapshot` in `Sources/LaconiqMacOS/AXElementReader.swift` clamps again with `min(max(options.maxDepth, 1), SnapshotOptions.maxDepthCap)` and walks with that value. The walk starts at depth 0. A node is included when its depth is less than or equal to the limit. Children are read only when the current depth is still below the limit. At the cap, a node at depth 50 is included and its children are not.

The mock driver drops a node once `depth` is greater than `options.maxDepth`. Options built with `SnapshotOptions` already hold a depth of at most 50.

```json
{"app": "Example"}
```

```json
{"app": "Example", "max_depth": 12}
```

```json
{"app": "Example", "max_depth": 0}
```

```json
{"app": "Example", "max_depth": 80}
```

The first two calls walk at 12. The call with `0` walks at 1. The call with `80` walks at 50.
