# Snapshot string length

People read **LaconIQ Corridor**.

`SnapshotOptions.maxStringLength` is the character budget for text copied into a snapshot. Both initializers in `Sources/LaconiqCore/Driver/DriverTypes.swift` default that argument to 256. `SnapshotOptions.default` is the no-argument initializer, so it holds 256. The second initializer forwards its length into the first. The stored value is `max(maxStringLength, 1)`.

## A larger request

A requested length of 1 or more is kept, including a length above 256. A requested length below 1 is stored as 1.

These captures leave the argument off and use 256:

- `corridor snapshot` in `CLIRunner` passes skeleton, depth, and window.
- `desktop_snapshot` in `MCPServerEngine` passes skeleton, depth, element count, and window. The tool schema lists `app`, `skeleton`, `max_depth`, `max_elements`, and `session_id`.
- `AccessibilityBridge.captureSnapshot` passes skeleton, depth, and bounds.
- `DesktopService.selfHealLocator` passes depth 35 and a window id.

## What a cut looks like

On macOS, `AXElementReader.walkElement` calls `truncate` with the stored length.

```swift
public func truncate(_ str: String?, maxLength: Int) -> String? {
    guard let str = str else { return nil }
    return str.count <= maxLength ? str : String(str.prefix(maxLength))
}
```

A missing string stays missing. A string whose Swift `count` is at most the length is stored unchanged. A longer string is stored as the leading characters from `prefix`. `truncate("abcdef", maxLength: 4)` returns `abcd`. The result ends on the last kept character, and nothing is written after it.

The walk stores that result on:

- `title`, from `kAXTitleAttribute`
- `description`, from `kAXDescriptionAttribute`
- `identifier`, from `kAXIdentifierAttribute`
- `value`, when `kAXValueAttribute` is a string

A secure field stores `value` as the whole marker `[PROTECTED_SECURE_FIELD]`. That assignment sits ahead of `truncate`. A number from `kAXValueAttribute` is stored as `stringValue`. Role and subrole are stored as read.

The locator title hash is `computeTitleHash` of the title from before the cut. The locator identifier is the cut identifier.

`MockAccessibilityDriver.toUINode` copies the fixture title, description, identifier, and value as written. That path leaves `maxStringLength` unread. A secure mock element stores `[PROTECTED_SECURE_FIELD]`.

The other snapshot bounds are in [Caps](caps.md).
