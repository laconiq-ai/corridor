# Snapshot skeleton

People read **LaconIQ Corridor**.

The snapshot skeleton flag is false unless the call turns it on. `SnapshotOptions` in `Sources/LaconiqCore/Driver/DriverTypes.swift` takes `skeleton: Bool = false`. `SnapshotOptions.default` is `SnapshotOptions()`, so that value is false. The initializer that takes `skeletonOnly` defaults `skeletonOnly` to false and stores it in `skeleton`.

## Where a snapshot sets the flag

`desktop_snapshot` in `Sources/LaconiqCore/Protocol/MCPServerEngine.swift` sets `skeleton` from `args["skeleton"]` when that value is a `Bool`. Any other value, including a missing key, is false. The handler passes the bool into `SnapshotOptions` with the depth, the element count, and `args["window"]`.

The `desktop_snapshot` schema in `Sources/LaconiqCore/Protocol/ToolRegistry.swift` lists `skeleton` as a boolean. The description says: "If true, filter out non-actionable intermediate groups. Defaults to false." `app` is the only required property.

`corridor snapshot` in `Sources/LaconiqCore/CLI/CLIRunner.swift` passes the parsed bool into `SnapshotOptions`. `parseCommand` sets that bool when the token list still contains `--skeleton` or `--interactive-only`. `extractFlag` matches those tokens exactly. Both flags set the same bool. With neither token present, the bool is false, and the walk uses false.

`parseCommand` also names `-s` as the short form of `--skeleton`. The scan in `execute` runs first. A bare `-s` and the following token become the session, and `-s=<id>` becomes the session. Those tokens are removed before `parseCommand`, so on that path they leave skeleton false. `--skeleton` and `--interactive-only` remain in the command tokens and set skeleton true.

`DesktopService.snapshot` defaults `options` to `SnapshotOptions.default`. `corridor diff` and `corridor find` pass `.default`. `DesktopService.selfHealLocator` builds `SnapshotOptions(maxDepth: 35, targetWindowId: windowId)`, and the omitted `skeleton` argument is false. `AccessibilityBridge.captureSnapshot` defaults its `skeleton` argument to false and passes that into `SnapshotOptions`.

## What the macOS walk leaves out

`MacOSAccessibilityDriver.captureSnapshot` calls `AXElementReader.captureSnapshot`, which passes `options.skeleton` into `walkElement` (`Sources/LaconiqMacOS/AXElementReader.swift`).

The walk starts at depth 0. The root is the application element. When `targetWindowId` is set and that window exists, the root is that window and the depth is still 0.

`walkElement` reads the node, increments the counter, appends the locator, and walks children before the skeleton check. A child that returns nil stays out of the kept-children array. The check then runs.

With `skeleton` false, the check keeps the node. Every node that passed the depth guard and the element-count guard stays in the tree.

With `skeleton` true, `walkElement` returns nil when all of these are true:

- `depth` is greater than 1.
- `actions` is empty. The names are the array from `copyActionNames`.
- The kept children are empty.
- `title` is nil or empty. The check uses the truncated `kAXTitleAttribute`. A title of spaces is non-empty, so that title keeps the node.
- `value` is nil or empty. The check uses the truncated `kAXValueAttribute`, or `[PROTECTED_SECURE_FIELD]` when the secure check matched. The protected string is non-empty, so that value keeps the node.
- `role` is `AXGroup` or `AXGenericElement`. A missing role is stored as `AXUnknown`, and that role stays.

The parent omits a nil child, so the node is absent from `tree`. Children are decided first. A group whose children were all returned as nil has an empty kept-children array and can itself return nil when the rest of the list matches. Depth 0 and depth 1 fail `depth > 1`, so the root and its direct children stay, including an empty `AXGroup` or `AXGenericElement` at those depths.

The visit already happened. `element_count` includes the omitted node, and the node still counts toward `maxElements`. The locator list includes its ref. `MacOSAccessibilityDriver` registers that ref in `RefRegistry` and returns the locator list. `DesktopService.snapshot` saves the list. Later siblings are still visited.

The check uses role, depth, actions, kept children, title, and value. Description, identifier, subrole, bounds, `isEnabled`, and `isFocused` are already copied. An `AXGroup` or `AXGenericElement` deeper than 1, with an empty title, an empty value, no actions, and no kept children, is absent from the tree when `description` or `identifier` is set.

## Mock walk

`MockAccessibilityDriver.captureSnapshot` returns nil for an `AXGroup` or `AXGenericElement` when `options.skeleton` is true, `depth` is greater than 1, `node.actions` is empty, the kept children are empty, and the fixture `title` is nil or empty. The fixture `value` is unused in that check. A mock node with an empty title and a non-empty value is absent from the mock tree. The macOS walk keeps a node whose value is non-empty. The mock counter and the locator list already include the omitted node.

With `options.skeleton` false, the mock walk keeps the node.

## Other systems

On any system other than macOS, `UnverifiedAccessibilityDriver.captureSnapshot` throws `DriverError.unverifiedPlatform`. The skeleton flag is unread on that path.

See [Snapshot](snapshot.md), [Snapshot child walk](children.md), and [Snapshot actions](actions.md).
