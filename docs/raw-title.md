# Raw accessibility title

People read **LaconIQ Corridor**.

`titleHash` uses the accessibility title before `maxStringLength` truncation.

## The snapshot walk

On macOS, `MacOSAccessibilityDriver.captureSnapshot` builds each element in `AXElementReader.walkElement` ([`Sources/LaconiqMacOS/AXElementReader.swift`](../Sources/LaconiqMacOS/AXElementReader.swift)). The walk copies `kAXTitleAttribute` into `rawTitle`. That value is the accessibility title, the full attribute string.

The node stores a second string, the length cut of that title:

```swift
let title = truncate(rawTitle, maxLength: maxStringLength)
```

`truncate` returns nil when `rawTitle` is nil. It returns `rawTitle` when `rawTitle.count` is at most `maxStringLength`. It returns `String(rawTitle.prefix(maxStringLength))` when the count is greater. The return value is a new string, and `rawTitle` stays the attribute copy. `UIElementNode` in [`Sources/LaconiqCore/Models/UIModels.swift`](../Sources/LaconiqCore/Models/UIModels.swift) is built with `title: title`. The cut, the default of 256, and the other fields that pass through `truncate` are in [Snapshot string length](string-cap.md).

The locator hashes the original accessibility title:

```swift
let titleHash = computeTitleHash(rawTitle)
```

`ElementLocator.titleHash` stores that result. `computeTitleHash` takes a single `String?`. A nil title returns nil. An empty title returns nil. Any other title is hashed over `title.utf8`, every UTF-8 byte of the string passed in. [Title hash](title-hash.md) records the djb2 seed, the wrapping update, and the 16 lowercase hex digits.

A title within `maxStringLength` is the same text on the node and in the hash input. A longer title is the leading characters on `UIElementNode.title` and the full accessibility title in `titleHash`.

`getWindowIdentifier` runs earlier in the same walk, while the window id is still missing. Its `w-title-` fallback hashes a fresh copy of `kAXTitleAttribute`. [Window id](window-id.md) covers that string. The element's `titleHash` remains `computeTitleHash(rawTitle)`.

The locator's `identifier` is `truncate(rawIdentifier, maxLength: maxStringLength)`. That stored identifier is in [Accessibility identifier](identifier.md).

## Verification

When `locator.titleHash` is present, `MacOSAccessibilityDriver` copies the live `kAXTitleAttribute` into `liveTitle` and calls `elementReader.computeTitleHash(liveTitle)`. The live attribute is the hash input. The 16-digit result is compared with the stored `titleHash`.

## Self-heal

`DesktopService.selfHealLocator` captures the window again with `SnapshotOptions(maxDepth: 35, targetWindowId: windowId)`, so `maxStringLength` stays at its default. Each new locator still takes `titleHash` from `computeTitleHash(rawTitle)` on that capture. When the stored identifier is nil, empty, or different from the new locator's identifier, a candidate whose `titleHash` equals the original is kept.

## Mock

`MockAccessibilityDriver.captureSnapshot` stores `node.computeTitleHash()` as `titleHash`. `MockElementNode.computeTitleHash` hashes the fixture `title`. The snapshot options are in scope, and `maxStringLength` is left unread. `toUINode` copies that same fixture title onto the node.

## Press locator

When `configuration.requireApprovalForMutations` is true, the press path in `DesktopService` sets `titleHash` to `DigestEngine.sha256(resolvedApp.name)`. The input is the application name. [Title hash](title-hash.md) separates this press locator from the snapshot locator.

## Other systems

On any system other than macOS, `UnverifiedAccessibilityDriver.captureSnapshot` throws `unverifiedPlatform` before a tree exists. The order above is the macOS walk, together with the mock walk.
