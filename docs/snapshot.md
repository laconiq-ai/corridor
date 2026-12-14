# Snapshot

LaconIQ Corridor reads one application's accessibility tree with `desktop_snapshot` and with `corridor snapshot`. The walk is bounded. The depth cap is 50.

`SnapshotOptions.maxDepthCap` is 50. That constant is the highest depth the accessibility reader walks, and the `desktop_snapshot` schema uses the same value. `max_depth` is an integer with minimum 1 and maximum 50. The schema text says the default is 12 and the cap is 50.

A missing depth is 12, on the MCP tool and on the CLI. The engine reads `max_depth`, then `maxDepth`, and otherwise uses 12. `SnapshotOptions` then clamps the request into the range 1 through 50. A value below 1 becomes 1. A value above 50 becomes 50. `AXElementReader` clamps again before the walk: `min(max(options.maxDepth, 1), SnapshotOptions.maxDepthCap)`.

The macOS walk starts at depth 0. The root is the application element. When `targetWindowId` is set and that window exists, the root is that window instead. A missing window throws `windowNotFound`. A node is included when its depth is less than or equal to the limit. Children are read only when the current depth is still below the limit and the element counter is still below `maxElementCount`. At the cap, a node at depth 50 is included and its children are not.

The default element budget is 1000. `max_elements` in the tool schema has maximum 1000. The reader stops once the counter reaches the budget it was given. The CLI snapshot command has no element-count flag, so it uses that default of 1000. Title, description, identifier, and value strings are truncated to `maxStringLength`, which defaults to 256. Bounds are included unless `includeBounds` is false. The CLI does not expose that flag, so a CLI snapshot includes bounds.

Before any value is read, a secure text field or a credential-named field is masked. Its value in the tree is `[PROTECTED_SECURE_FIELD]`. Other values come from `kAXValueAttribute`. The reader sets a 2 second accessibility messaging timeout, and it turns on `AXEnhancedUserInterface` and `AXManualAccessibility` so Chromium and Electron web views can appear in the tree.

Each included node gets a ref id of the form `@<snapshotId>:e<n>`. `DesktopService.snapshot` stores those locators on the session. The store keeps at most 500 locators and expires them after 15 minutes. The session id defaults to `default`.

The returned `SnapshotResult` has `snapshot_id`, `app`, `pid`, `element_count`, and `tree`. When this process already captured that application, the result also includes `diff` against the previous snapshot.

`--skeleton` on the CLI, and `skeleton` on the tool, drop empty `AXGroup` and `AXGenericElement` nodes that have no actions, no title, no value, and no children, when depth is greater than 1. `--interactive-only` is the same CLI flag. `--window` sets the window id. `--depth` and `--max-depth` set the depth. The app is a localized name, a bundle id, or a numeric PID.

```sh
corridor snapshot --app Example --depth 12
```

```json
{"app": "Example", "max_depth": 12, "session_id": "default"}
```

Self-healing asks for a fresh capture at depth 35, limited to one window. 35 is inside the cap, so the clamp leaves it at 35.

Off macOS, `UnverifiedAccessibilityDriver.captureSnapshot` throws and does not walk a tree. The mock driver drops a node once `depth` is greater than `options.maxDepth`. That depth has already been clamped to the cap.
