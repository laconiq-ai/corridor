# Title hash

LaconIQ Corridor stores `titleHash` on an element locator. `target_digest` is the SHA-256 of a canonical string whose last field is that stored value.

## Snapshot locator

`AXElementReader.walkElement` in [`Sources/LaconiqMacOS/AXElementReader.swift`](../Sources/LaconiqMacOS/AXElementReader.swift) copies `kAXTitleAttribute` into `rawTitle`. It calls `computeTitleHash(rawTitle)` and stores the result on the `ElementLocator`. The text shown on the element node is `truncate(rawTitle, maxLength: maxStringLength)`. The hash input is `rawTitle`, the attribute copied before that truncation.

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

A nil title stores nil. An empty title stores nil.

The attribute-verification comment in `MacOSAccessibilityDriver` calls this djb2. The accumulator is a `UInt64` and starts at `5381`. Each byte of `title.utf8` replaces it with `(hash * 33 + byte)` wrapped at 2^64. Shifting left by 5 and adding the old hash is the multiply by 33. `&+` is the wrapping add. `title.utf8` is the UTF-8 bytes of the scalars the string already holds.

`String(format: "%016llx", hash)` writes 16 lowercase hex digits, padded with zeros on the left.

The title `OK` is the bytes `79` and `75`.

1. Start at `5381`.
2. `5381 * 33 + 79 = 177652`.
3. `177652 * 33 + 75 = 5862591`, which is `0x5974bf`.
4. The stored `titleHash` is `00000000005974bf`.

`é` as the single scalar U+00E9 (bytes `195`, `169`) stores `0000000000598411`. The two scalars `e` and combining acute (bytes `101`, `204`, `129`) store `000000000b887b57`.

When a stored `titleHash` is present, verification reads the live `kAXTitleAttribute` and calls `computeTitleHash` again. The live 16-hex string is compared with the stored one.

## Mock locator

`MockElementNode.computeTitleHash` in [`Sources/LaconiqMock/MockAccessibilityDriver.swift`](../Sources/LaconiqMock/MockAccessibilityDriver.swift) uses the same seed, the same wrapping update, and the same 16-digit print. A nil `title` returns nil. An empty `title` walks zero bytes, leaves the accumulator at `5381`, and stores `0000000000001505`. `captureSnapshot` stores that return value as `titleHash`.

## Press locator

When `configuration.requireApprovalForMutations` is true, `DesktopService` builds a synthetic locator for the press ticket in [`Sources/LaconiqCore/Service/DesktopService.swift`](../Sources/LaconiqCore/Service/DesktopService.swift). Its `titleHash` is `DigestEngine.sha256(resolvedApp.name)`.

`DigestEngine.sha256` in [`Sources/LaconiqCore/Persistence/ApprovalStore.swift`](../Sources/LaconiqCore/Persistence/ApprovalStore.swift) hashes the UTF-8 bytes of that application name. The return format is `%08x` eight times, 64 lowercase hex characters. The role on this locator is `AXApplication`. `pathIndices` is empty. `identifier` is `keyCombo.rawString`.

## Window id

`AXElementReader.getWindowIdentifier` uses the same 16-hex function for one window-id shape. `AXUIElementGetWindow` succeeding with an id greater than 0 returns `w-` plus that id. A non-empty window title on the other path returns `w-title-` plus `computeTitleHash(title)`. A missing or empty title on that path returns `w-default`.

That string is stored as `windowId`. The window element's `titleHash` is `computeTitleHash` of its raw title, the 16 hex digits. `windowId` is the field that carries the `w-title-` prefix. The mock driver stores `MockWindow.id` as `windowId`.

## target_digest

`ElementLocator.canonicalTargetString` in [`Sources/LaconiqCore/Driver/DriverTypes.swift`](../Sources/LaconiqCore/Driver/DriverTypes.swift) joins seven fields with `|`:

```text
bundleId|windowId|path|role|subrole|identifier|titleHash
```

`path` is `pathIndices` written as decimal integers and joined with `/`. A nil `titleHash` is an empty last field. The six `|` separators stay.

`ApprovalTicket.computeTargetDigest` passes that whole string to `DigestEngine.sha256`. The result is 64 lowercase hex characters. `createTicket` stores it as `targetDigest` on the ticket. Approval JSON and `desktop_get_ticket` expose the same string as `target_digest`.

A snapshot locator puts its 16-hex `titleHash` in that last field. A nil result from `computeTitleHash` leaves the last field empty. A press locator puts the 64-hex SHA-256 of `resolvedApp.name` in that last field. The raw title stays on the element node. The canonical string carries the stored `titleHash`.

`withExpiresAt` copies `titleHash` onto the stored locator. `createTicket` hashes the locator, then stores that copy. `consumeTicket` runs `computeTargetDigest` on the stored locator and requires the same hex string.

The other six fields, and `arguments_digest`, are in [docs/digests.md](digests.md).
