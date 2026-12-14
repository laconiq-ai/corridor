# Element JSON

People read **LaconIQ Corridor**.

A snapshot element is a `UIElementNode` in `Sources/LaconiqCore/Models/UIModels.swift`. `SnapshotResult.tree` is that node, and every entry in `children` is the same type. `SnapshotDiffResult.added_elements` stores the same nodes, children included. `UIElementNode` has no custom encoder. Synthesized encoding follows `CodingKeys`. A nil optional contributes no key. The key is absent.

The snapshot command encodes that tree with `JSONEncoder` and `[.prettyPrinted, .sortedKeys]` in `Sources/LaconiqCore/CLI/CLIRunner.swift`. `desktop_snapshot` encodes it with `JSONEncoder()` in `MCPServerEngine.toJSONObject`, then reads the bytes back with `JSONSerialization`. Both writers keep a key only when the synthesized encoder emitted it. `[.sortedKeys]` orders the keys that are present.

## Keys omitted when the value is missing

These six keys are the optional properties. A nil value leaves the key out:

| JSON key | Property |
| --- | --- |
| `subrole` | `subrole` |
| `title` | `title` |
| `value` | `value` |
| `description` | `desc` |
| `identifier` | `identifier` |
| `bounds` | `bounds` |

An empty string is a value, so the key is written. `AXElementReader.truncate` returns nil only when its input is nil. A copied `""` stays `""` after truncation. `subrole` is stored without truncation, and an empty subrole string is written the same way.

A missing key decodes as nil. Synthesized decoding uses the optional decode for these six properties.

## Where the macOS walk leaves a value missing

`AXElementReader.walkElement` in `Sources/LaconiqMacOS/AXElementReader.swift` builds the node. `copyAttribute` returns nil when `AXUIElementCopyAttributeValue` is anything other than `.success`, or when the value is not the requested type.

- `subrole` is nil when `kAXSubroleAttribute` yields no string.
- `title` is nil when `kAXTitleAttribute` yields no string. `truncate` keeps that nil.
- `description` is nil when `kAXDescriptionAttribute` yields no string. `truncate` keeps that nil. The JSON name is `description`.
- `identifier` is nil when `kAXIdentifierAttribute` yields no string. `truncate` keeps that nil.
- `value` is nil when the field is not secure and `kAXValueAttribute` yields neither a string nor an `NSNumber`. A string is truncated and stored. A number is stored with `NSNumber.stringValue`. A secure field stores `[PROTECTED_SECURE_FIELD]` and leaves `kAXValueAttribute` unread, so `value` is present on that field.
- `bounds` is nil when `includeBounds` is false, and when `includeBounds` is true but position or size does not come back. The rectangle, the four numbers, and the two attribute reads are in [Snapshot element frame](frame.md).

`kAXRoleDescriptionAttribute` is read for the secure-field check. `UIElementNode` has no property for it, so the element JSON has no role-description key.

## Keys written on every element

These six properties are required. A missing accessibility value still produces a key:

| JSON key | Property | Value when the accessibility read yields nothing |
| --- | --- | --- |
| `ref_id` | `refId` | The walk always assigns `@<snapshotId>:e<n>` before it builds the node. |
| `role` | `role` | `AXUnknown` when `kAXRoleAttribute` yields no string. |
| `is_enabled` | `isEnabled` | `true` when `kAXEnabledAttribute` yields no `Bool`. |
| `is_focused` | `isFocused` | `false` when `kAXFocusedAttribute` yields no `Bool`. |
| `actions` | `actions` | `[]` when `AXUIElementCopyActionNames` yields no names. |
| `children` | `children` | `[]` when the node has no kept children. |

`actions` and `children` are written as arrays, including an empty array. When `bounds` is present it is a `WindowBounds` object with `x`, `y`, `width`, and `height`.

A skeleton drop removes a whole `AXGroup` or `AXGenericElement` from its parent. The parent that stays in the tree still has a `children` array.

## Mock elements

`MockAccessibilityDriver.toUINode` fills the same struct. `subrole`, `title`, `value`, and `desc` stay nil when those fixture fields are nil, and those four JSON keys are then absent. A secure mock node, or a node whose `subrole` is `AXSecureTextField`, stores `[PROTECTED_SECURE_FIELD]` in `value`. `identifier` is `MockElementNode.id`, a string, so a mock element writes `identifier`. `bounds` is the fixture rectangle when `includeBounds` is true, including a zero rectangle, and nil when the flag is false.

`Fixtures/mock/world/snapshot-mock-editor.json` is encoder output for that driver. The Save button writes `title`, `identifier`, and `bounds`, and leaves out `subrole`, `description`, and `value`. The password field writes `subrole` as `AXSecureTextField` and `value` as `[PROTECTED_SECURE_FIELD]`, and leaves out `description`.

Ticket files and session locators omit a different set of keys. Those keys are in [Encoding](encoding.md). Attribute copies are in [Attributes](attributes.md). The child walk is in [Snapshot child walk](children.md).
