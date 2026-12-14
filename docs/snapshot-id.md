# Snapshot id

LaconIQ Corridor assigns a snapshot id in the accessibility driver when it captures a tree. `corridor diff` and `desktop_diff_snapshots` then read one earlier snapshot for that application's pid from memory on the service.

## Assignment

On macOS, `MacOSAccessibilityDriver.captureSnapshot` builds the id under its lock, then adds 1 to `snapshotCounter`. The counter starts at 1.

The id is `s<driver-process-pid>_<unix-second & 0xFFFF>_<counter>`.

The first number is `ProcessInfo.processInfo.processIdentifier`, the process that is running the driver. The middle number is `Int(Date().timeIntervalSince1970) & 0xFFFF`, the low 16 bits of the current unix second, from 0 through 65535. The last number is the counter for this capture. The first capture on a fresh driver ends in `_1`.

A driver process id of 4321, a masked second of 900, and a counter of 1 produce `s4321_900_1`.

The counter advances before `AXElementReader` walks the tree. The reader copies the id onto `SnapshotResult.snapshotId`, which JSON encodes as `snapshot_id`. Each included element gets a ref `@<snapshotId>:e<n>`. The element counter starts at 0 and increases before the ref is formed, so the first element is `e1`. `RefRegistry.registerSnapshot` runs after the walk returns and stores this id as the active snapshot. A walk that throws has already consumed that counter value.

`AccessibilityBridge.captureSnapshot` assigns `s` plus the first 8 characters of a lowercased UUID string. `corridor snapshot` and `corridor diff` take their id from `DesktopService.snapshot`, which calls `driver.captureSnapshot`. On macOS that method is `MacOSAccessibilityDriver.captureSnapshot`.

`MockAccessibilityDriver.captureSnapshot` assigns `s` plus `activeSnapshotIndex`, then adds 1. The index starts at 1, so the first mock id is `s1`. Mock refs use the same `@<snapshotId>:e<n>` form. `reset()` sets the index back to 1.

`UnverifiedAccessibilityDriver.captureSnapshot` throws `DriverError.unverifiedPlatform`.

`DesktopService.selfHealLocator` calls `driver.captureSnapshot` directly. On macOS that call takes the next counter value and its own snapshot id. The healed result is a locator.

## How diff looks one up

`DesktopService` holds `lastSnapshotByApp`, a dictionary of `SnapshotResult` values, on that service instance. A new service starts with an empty map.

`snapshot` resolves the caller's app string with `AppQuery.fromString` and `driver.resolveApplication`. The string may be a localized name, a bundle id, or a numeric pid. After `referenceStore.save` returns, the method locks and reads one entry:

`lastSnapshotByApp["\(resolvedApp.pid)"]`

The key is the target application's pid as a decimal string. The method also stores the new snapshot under `resolvedApp.name`. The read uses the pid string. The session id is the locator session, `default` when the caller omits it, and the pid key is the same for every session on this service.

A save that throws returns before the map is read or written. The driver has already taken the next id.

When the pid key already holds a snapshot, `diffSnapshots` compares that stored snapshot with the capture just made. `base_snapshot_id` is the stored snapshot's `snapshotId`. `target_snapshot_id` is the new snapshot's `snapshotId`. The summary is `Diff between snapshot '<base>' and '<target>': +<added> added, -<removed> removed, ~<modified> modified.`

`diffSnapshots` flattens each tree from prefix `0`. A node with a non-empty identifier is keyed by `<role>:id:<identifier>`. Every other node is keyed by `<role>:<child-index path>:<last segment of refId>`. A key present only in the target is an added element. A key present only in the base contributes that node's ref id to `removed_ref_ids`. A key in both trees records a modification when value, title, description, focus, or enabled state differs. Those change names are `value`, `title`, `description`, `is_focused`, and `is_enabled`.

The method then stores the new snapshot, with `diff` attached, under the pid key and under the application name. The next read of that pid returns this snapshot, and the following comparison uses its `snapshotId` and its `tree`.

When the pid key has no entry, the new snapshot is still stored and `diff` stays unset. `corridor diff` and `desktop_diff_snapshots` both call `snapshot` with `SnapshotOptions.default`, then read `diff`. With `diff` unset they return `base_snapshot_id` as an empty string, `target_snapshot_id` set to the new snapshot id, and empty `added_elements`, `removed_ref_ids`, and `modified_elements`. The summary is `First snapshot captured for '<app>' (<count> elements). No prior snapshot to diff against.` The app text in that sentence is the app argument the caller passed.

`corridor snapshot` uses the same `snapshot` method, so a later snapshot for that pid includes `diff` when an earlier entry exists.

`corridor diff` takes `--app` or `-a`, or one positional app argument, and an optional `--session` or `-s`. `desktop_diff_snapshots` requires `app` and accepts `session_id`.

A self-heal capture spends a driver id and leaves `lastSnapshotByApp` as it was. The next diff reads the snapshot `DesktopService.snapshot` last stored for that pid.

```sh
corridor diff --app Example
```

```json
{"app": "Example", "session_id": "default"}
```
