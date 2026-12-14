# Description

People read **LaconIQ Corridor**.

A snapshot element's description is the JSON key `description`. On macOS that string is a copy of the accessibility attribute `kAXDescriptionAttribute`. The title on the same element is a separate copy of `kAXTitleAttribute`.

## The macOS copy

`DesktopService.snapshot` asks the platform driver for a tree. On macOS, `MacOSAccessibilityDriver.captureSnapshot` calls `AXElementReader.captureSnapshot`. `AccessibilityBridge.captureSnapshot` calls that same reader. Each element is built in `walkElement` in [`Sources/LaconiqMacOS/AXElementReader.swift`](../Sources/LaconiqMacOS/AXElementReader.swift).

The walk copies the description and the title before it reads a value:

```swift
let rawDesc: String? = copyAttribute(element, kAXDescriptionAttribute)
let rawTitle: String? = copyAttribute(element, kAXTitleAttribute)
```

`copyAttribute` calls `AXUIElementCopyAttributeValue`. It returns a `String` when the call returns `.success` and the value is a `String`. Every other result is nil.

The node type is `UIElementNode` in [`Sources/LaconiqCore/Models/UIModels.swift`](../Sources/LaconiqCore/Models/UIModels.swift). The description lives on the property `desc`. `CodingKeys` names that property `description` in JSON. The title lives on `title`, and the JSON key is `title`.

Both strings pass through `truncate` with `maxStringLength`. `SnapshotOptions` defaults that limit to 256 and stores `max(maxStringLength, 1)`. `truncate` returns nil for a nil input. An empty string stays `""`. A longer string keeps the first `maxStringLength` characters, counted with `String.count` and cut with `String.prefix`.

The node is then built with `title: title` and `desc: desc`. Each field holds the string from its own attribute. A nil description stays nil when a title was copied, and a nil title stays nil when a description was copied. Synthesized encoding omits a nil optional, so a missing description leaves the `description` key out. An empty description is written as `"description": ""`. A missing or empty title follows the same encoding rule for the `title` key.

The same first step also copies `kAXRoleDescriptionAttribute` into `rawRoleDesc`. `UIElementNode` has no property for the role description. The JSON `description` is the `kAXDescriptionAttribute` string.

## How the title is used beyond the node

`walkElement` hashes the title before truncation and stores that hash on the locator:

```swift
let titleHash = computeTitleHash(rawTitle)
```

`computeTitleHash` returns nil for a nil or empty title. Otherwise it is djb2 over `title.utf8`, printed as 16 lowercase hex digits. [Title hash](title-hash.md) records the arithmetic. `ElementLocator` stores `titleHash` with the role, subrole, and identifier. The description text stays on the snapshot node.

When the locator's `titleHash` is present, attribute verification in `MacOSAccessibilityDriver` reads the live `kAXTitleAttribute`, hashes it with `computeTitleHash`, and compares that hex string with the stored hash.

When the role is `AXWindow` and this walk has no window id yet, `getWindowIdentifier` calls `AXUIElementGetWindow`. A positive window id becomes `w-<id>`. When that call yields no id and a fresh copy of `kAXTitleAttribute` is a non-empty string, the window id is `w-title-` plus `computeTitleHash` of that title. With neither a window id nor a title, the id is `w-default`. [Window id](window-id.md) covers that path.

## Skeleton, secure fields, diff, and find

With `skeleton` set, the walk drops an `AXGroup` or `AXGenericElement` when the depth is greater than 1, the node has no actions and no children, and the title and the value are each nil or empty. The description has already been copied onto the node. The drop looks at the title and the value.

`isSecureField` sees the raw description and the raw title, along with the role, subrole, identifier, and role description, before any read of `kAXValueAttribute`. A secure field stores `[PROTECTED_SECURE_FIELD]` in `value`. `description` and `title` remain the truncated attribute strings, including when those strings contain a credential keyword.

`DesktopService.diffSnapshots` writes a title change under the key `title` and a description change under the key `description`.

`corridor find` and `desktop_find_elements` pass one `text` argument as both `titleContains` and `descContains`. `queryElements` accepts the element when the title contains that text and the description contains that text. A nil or empty title skips the element. A nil or empty description skips the element. An exact title match, ignoring case, adds 0.4 to the score. Any other title match adds 0.25. A description match adds 0.2, with the same addition for an exact description and a partial one. The reason list says `title` for the title hit and `desc` for the description hit. The match object still returns that element's `title` and `description`. With no `text` argument, both filters are nil and this pair of checks is skipped. [Find](find.md) covers the rest of the query.

## Mock and other systems

`MockAccessibilityDriver` copies `MockElementNode.desc` into `description` and `MockElementNode.title` into `title`. Those are fixture fields. `toUINode` leaves them untruncated. The locator hash comes from `computeTitleHash()` on the fixture title. The built-in mock nodes set `title` and leave `desc` nil, so those elements omit `description`. A mock skeleton drop removes an `AXGroup` or `AXGenericElement` when the depth is greater than 1, actions and children are empty, and the fixture title is nil or empty.

The fallback driver for any operating system other than macOS throws `unverifiedPlatform` from `captureSnapshot`. The attribute copy above is the macOS walk.

See [Attributes](attributes.md), [Element JSON](element-json.md), and [Role description](role-description.md).
