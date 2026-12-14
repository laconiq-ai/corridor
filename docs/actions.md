# Snapshot actions

People read **LaconIQ Corridor**.

A snapshot stores an `actions` array on each element that remains in the tree. The property is `UIElementNode.actions` in `Sources/LaconiqCore/Models/UIModels.swift`. The type is `[String]`. The JSON key is `actions`. The initializer default is `[]`.

## Names copied on macOS

`AXElementReader.walkElement` in `Sources/LaconiqMacOS/AXElementReader.swift` sets that array from `copyActionNames`. `MacOSAccessibilityDriver.captureSnapshot` calls the reader. `AccessibilityBridge.captureSnapshot` calls the same reader. `DesktopService.snapshot` returns the snapshot the driver built, and the array stays as the walk stored it.

`copyActionNames` calls `AXUIElementCopyActionNames`. When the call returns `.success` and the value bridges to `[String]`, the node stores that array. The names stay in the order the copy returned. `maxStringLength` cuts title, description, identifier, and value. Action names are stored whole.

A secure field still receives this copy. The secure check stores `[PROTECTED_SECURE_FIELD]` in `value` and leaves `kAXValueAttribute` unread. The action-name copy still runs.

Each string is an accessibility action name from that copy.

## Empty array

`copyActionNames` returns `[]` when any of these is true:

- `AXUIElementCopyActionNames` returns a result other than `.success`.
- The copied value does not bridge to `[String]`.
- The call succeeds and the list of names is empty.

All three store the same array. The element JSON still includes the key.

`actions` is a required `[String]`. Synthesized `Codable` writes the key for every node. An empty array is JSON `[]`.

`corridor snapshot` prints the tree through `printJSONEnvelope` in `Sources/LaconiqCore/CLI/CLIRunner.swift`. That encoder uses `[.prettyPrinted, .sortedKeys]`. `desktop_snapshot` encodes the snapshot with `JSONEncoder()` in `MCPServerEngine.toJSONObject`, then reads the bytes back with `JSONSerialization`. `[.sortedKeys]` orders object keys. The names inside `actions` stay in copy order.

A node that remains in the tree can carry `[]`. An empty list removes the node only when the skeleton rules below also match.

## Skeleton

With `skeleton` set, the macOS walk returns nil for an `AXGroup` or `AXGenericElement` when the depth is greater than 1, `actions` is empty, the kept children are empty, and the title and value are empty. That node is absent from its parent, so its array is absent too. The walk has already assigned the ref and appended the locator. The action names live on the tree node, so a dropped node leaves them out of the snapshot. `ElementLocator` in `Sources/LaconiqCore/Driver/DriverTypes.swift` records the ref, the path, the role, and the secure flag.

A kept node still stores `[]` when the copy was empty. That includes a node with a title, a value, or a kept child, a node at depth 0 or 1, and a node whose role is anything other than `AXGroup` or `AXGenericElement`.

The mock walk in `MockAccessibilityDriver.captureSnapshot` drops an `AXGroup` or `AXGenericElement` at depth greater than 1 when `actions` is empty, the kept children are empty, and the title is empty. The macOS drop also requires an empty value. A dropped mock node is absent. A kept mock node still carries its array.

## Mock world

`MockElementNode.actions` defaults to `[]`. `toUINode` copies that array onto `UIElementNode`.

The default mock world sets `["AXPress"]` on the Save button (`btn_save`), the Submit button (`btn_submit`), and the terminal command field (`term_input`). Every other node in that world uses the default, so the snapshot stores `[]`. The password field is one of those empty nodes.

`Fixtures/mock/world/snapshot-mock-editor.json`, `Fixtures/mock/world/snapshot-mock-terminal.json`, and `Fixtures/mock/world/snapshot-mock-settings.json` are that output. Save, Submit, and the command field write one name, `AXPress`. The editor window, toolbar, document field, password field, terminal group, prompt, settings window, and username field write `[]`.

## Later copies of the same array

When this process already captured that application, `DesktopService.snapshot` sets `diff`. `added_elements` holds `UIElementNode` values from the new tree, and each of those nodes still has its `actions` array, including `[]`. `diffSnapshots` compares `value`, `title`, `description`, `is_focused`, and `is_enabled`. The names remain on `tree`.

Off macOS, `UnverifiedAccessibilityDriver.captureSnapshot` throws `DriverError.unverifiedPlatform` and builds no tree.

See [Element JSON](element-json.md), [Attributes](attributes.md), and [Snapshot](snapshot.md).
