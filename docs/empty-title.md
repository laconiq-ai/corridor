# Nil and empty title hash

People read **LaconIQ Corridor**.

A snapshot element stores the return value of `computeTitleHash` on `ElementLocator.titleHash`. A nil title returns nil from the macOS reader and from the mock node. An empty title returns nil from the macOS reader. An empty title on the mock node returns `0000000000001505`.

## macOS reader

`AXElementReader.computeTitleHash` in [`Sources/LaconiqMacOS/AXElementReader.swift`](../Sources/LaconiqMacOS/AXElementReader.swift) takes one `String?`:

```swift
public func computeTitleHash(_ title: String?) -> String? {
    guard let title = title, !title.isEmpty else { return nil }
    var hash: UInt64 = 5381
    for byte in title.utf8 {
        hash = ((hash << 5) &+ hash) &+ UInt64(byte)
    }
    return String(format: "%016llx", hash)
}
```

A nil argument fails `guard let` and the function returns nil. An empty string fails `!title.isEmpty` and the function returns nil. `String.isEmpty` is true when the string contains no characters. Both returns happen before `5381` is stored and before `title.utf8` is read. `String(format: "%016llx", hash)` runs for a title that contains at least one character.

A title of one or more characters, including a title made only of spaces, passes the guard. The seed, the wrapping update, and the 16 lowercase hex digits for that title are in [Title hash](title-hash.md).

### What the walk stores

`walkElement` copies `kAXTitleAttribute` with `copyAttribute`. That helper returns nil when `AXUIElementCopyAttributeValue` is unsuccessful or the value is not a `String`. A successful copy of `""` is an empty string.

```swift
let rawTitle: String? = copyAttribute(element, kAXTitleAttribute)
let title = truncate(rawTitle, maxLength: maxStringLength)
let titleHash = computeTitleHash(rawTitle)
```

`computeTitleHash(rawTitle)` is stored on `ElementLocator.titleHash`.

`truncate` returns nil when `rawTitle` is nil. It returns `rawTitle` when `rawTitle.count` is at most `maxStringLength`. The empty string has count 0, so `truncate` returns `""`. The node is built with `title: title`.

A nil `rawTitle` stores nil on `titleHash` and nil on `UIElementNode.title`. An empty `rawTitle` stores nil on `titleHash` and `""` on `UIElementNode.title`. The hash input is `rawTitle`, the attribute copy. [Raw accessibility title](raw-title.md) covers a title that still has characters after that copy.

### Live check

`MacOSAccessibilityDriver` compares titles when the stored hash is present:

```swift
if let expectedTitleHash = locator.titleHash {
    let liveTitle = liveTitleVal as? String
    let liveTitleHash = elementReader.computeTitleHash(liveTitle)
    if liveTitleHash != expectedTitleHash {
```

A stored nil skips the block. The live `kAXTitleAttribute` stays unread for this comparison.

When the stored hash is present and the live attribute is nil or `""`, `computeTitleHash(liveTitle)` returns nil. That nil differs from the stored hash. The outcome is `.targetChanged`, and the reason string is:

```swift
"Element title mutated: hash '\(liveTitleHash ?? "")' does not match expected '\(expectedTitleHash)'."
```

A nil `liveTitleHash` substitutes `""`, so the hash quotes in that sentence are empty.

### Window id

`getWindowIdentifier` calls `computeTitleHash` inside the branch that already requires a non-empty `kAXTitleAttribute`:

```swift
if let title: String = copyAttribute(windowElement, kAXTitleAttribute), !title.isEmpty {
    return "w-title-\(computeTitleHash(title) ?? "unknown")"
}
return "w-default"
```

A nil or empty window title misses that branch. With no `AXUIElementGetWindow` result whose id is greater than 0, the function returns `w-default`. [Window id](window-id.md) lists the three id strings.

The window element's locator still stores `computeTitleHash(rawTitle)`. For a nil or empty window title, that stored field is nil. `windowId` on the same locator is the `w-` string when the numeric id was accepted, and `w-default` when that id is missing.

## Mock node

`MockElementNode.computeTitleHash` in [`Sources/LaconiqMock/MockAccessibilityDriver.swift`](../Sources/LaconiqMock/MockAccessibilityDriver.swift) reads the fixture property `title`:

```swift
public func computeTitleHash() -> String? {
    guard let title = title else { return nil }
    var hash: UInt64 = 5381
    for byte in title.utf8 {
        hash = ((hash << 5) &+ hash) &+ UInt64(byte)
    }
    return String(format: "%016llx", hash)
}
```

A nil `title` returns nil. An empty `title` passes the guard. `title.utf8` then yields no bytes, the loop visits nothing, and the accumulator stays `5381`. `5381` printed with `%016llx` is `0000000000001505`.

`captureSnapshot` stores the return value as `titleHash: node.computeTitleHash()`. A fixture title of nil stores nil. A fixture title of `""` stores `0000000000001505`. `toUINode` copies the fixture `title` onto `UIElementNode.title`, so the node title is `""` while `titleHash` is those 16 digits.

After the role check, verification calls `node.computeTitleHash()` and compares when the stored hash is present:

```swift
let liveTitleHash = node.computeTitleHash()
if let expectedHash = locator.titleHash, liveTitleHash != expectedHash {
```

A stored nil skips the comparison. A stored `0000000000001505` matches a live empty title, because the live call returns the same 16 digits. A live nil title returns nil. That nil differs from `0000000000001505`, the outcome is `.targetChanged`, and the reason is `Element title mutated (hash: \(liveTitleHash ?? "") vs expected \(expectedHash)).`

## Self-heal

`DesktopService.selfHealLocator` reaches the title branch when the identifier match failed:

```swift
} else if let targetHash = locator.titleHash, loc.titleHash == targetHash {
    candidates.append(loc)
}
```

`let targetHash = locator.titleHash` requires a stored hash. A nil result from the macOS reader leaves this candidate off the list. The mock empty-title value `0000000000001505` is present, so a new locator with that same string can be kept.

## Canonical string

`ElementLocator.canonicalTargetString` in [`Sources/LaconiqCore/Driver/DriverTypes.swift`](../Sources/LaconiqCore/Driver/DriverTypes.swift) writes `titleHash ?? ""` in the last field:

```text
bundleId|windowId|path|role|subrole|identifier|titleHash
```

A nil `titleHash` leaves the last field empty. The six `|` separators stay. `0000000000001505` is written as those 16 characters. Decoding uses `decodeIfPresent` for `titleHash`, so a locator JSON object with no `titleHash` key loads nil. [Title hash](title-hash.md) describes `target_digest` over the canonical string.
