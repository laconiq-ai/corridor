# Nil title hash

People read **LaconIQ Corridor**.

`ElementLocator.canonicalTargetString` in [`Sources/LaconiqCore/Driver/DriverTypes.swift`](../Sources/LaconiqCore/Driver/DriverTypes.swift) is the canonical delimited string for SHA-256 target digest generation. When `titleHash` is nil, that string writes an empty last field.

## The last field

```swift
public var canonicalTargetString: String {
    let pathStr = pathIndices.map(String.init).joined(separator: "/")
    return "\(bundleId ?? "")|\(windowId ?? "")|\(pathStr)|\(role)|\(subrole ?? "")|\(identifier ?? "")|\(titleHash ?? "")"
}
```

The seventh interpolation is `titleHash ?? ""`. A nil `titleHash` selects `""`. Interpolation of that empty string adds no characters. The `|` in front of the interpolation is a literal, so the string still contains it. Six `|` separators stay, and the last field is empty.

A stored `titleHash` of `""` adds no characters in that field either. Nil and `""` occupy the same empty last field. A stored hash is copied as its characters. This property leaves the hash function as it is.

The other six fields are written on the same return:

| Position | Field | Written as |
| --- | --- | --- |
| 1 | `bundleId` | the stored string, or empty when nil |
| 2 | `windowId` | the stored string, or empty when nil |
| 3 | path | `pathIndices` via `String.init`, joined with `/` |
| 4 | `role` | the stored string |
| 5 | `subrole` | the stored string, or empty when nil |
| 6 | `identifier` | the stored string, or empty when nil |
| 7 | `titleHash` | empty when nil |

`String.init` writes each path integer in decimal, with no spaces and no leading zeros. `[0, 2]` is `0/2`. An empty `pathIndices` is an empty third field. The field order when `titleHash` holds a stored value is in [docs/target-string.md](target-string.md).

With `bundleId` `com.laconiq.mock.editor`, `windowId` `win_1`, `pathIndices` `[0, 0]`, `role` `AXButton`, `subrole` nil, `identifier` `btn_save`, and `titleHash` nil, the interpolation writes:

```text
com.laconiq.mock.editor|win_1|0/0|AXButton||btn_save|
```

The fifth field is empty because `subrole` is nil. The seventh field is empty because `titleHash` is nil. The string ends with `|`. [`Fixtures/mock/approvals/ticket-mock-click-save-pending.json`](../Fixtures/mock/approvals/ticket-mock-click-save-pending.json) stores those same fields with `titleHash` `000000017c8c3f34`. [docs/target-string.md](target-string.md) records that file's canonical string and its `targetDigest`.

## How the locator holds nil

`titleHash` is `String?`. The initializer parameter defaults to nil, and the body assigns that value to `self.titleHash`. Decoding uses `decodeIfPresent` for the `titleHash` key, so a locator JSON object with no `titleHash` key loads nil, and a JSON null for that key loads nil.

`AXElementReader.walkElement` stores `computeTitleHash(rawTitle)` on the locator. That function returns nil for a nil title and for an empty title. `MockElementNode.computeTitleHash` returns nil when `title` is nil. Those returns are in [docs/empty-title.md](empty-title.md). The canonical string then writes the empty last field. The title text stays off this string.

## What is hashed

`ApprovalTicket.computeTargetDigest` in [`Sources/LaconiqCore/Persistence/ApprovalStore.swift`](../Sources/LaconiqCore/Persistence/ApprovalStore.swift) passes the whole canonical string to `DigestEngine.sha256`:

```swift
public static func computeTargetDigest(locator: ElementLocator) -> String {
    DigestEngine.sha256(locator.canonicalTargetString)
}
```

`sha256` hashes `Array(input.utf8)` and returns `String(format: "%08x%08x%08x%08x%08x%08x%08x%08x", h0, h1, h2, h3, h4, h5, h6, h7)`. A nil `titleHash` stays on that path. The function hashes the string that was written, empty last field included. The format string stays those eight `%08x` conversions.

`withExpiresAt` copies `titleHash` onto the new locator. A nil stays nil, and the copy's canonical string still ends with an empty last field. The comment on that method says the target digest ignores `expiresAt`.

`MacOSAccessibilityDriver.verifyElement` reaches the title comparison only inside `if let expectedTitleHash = locator.titleHash`. A nil `titleHash` leaves that comparison unentered. The match return still passes `locator.canonicalTargetString` as `digest`, so `liveTargetDigest` and `expectedTargetDigest` hold the canonical string, empty last field included. `MockAccessibilityDriver.verifyElement` does the same with `VerificationOutcome.valid` after `if let expectedHash = locator.titleHash`.

The ticket field `targetDigest` holds `DigestEngine.sha256` of that string. [docs/digests.md](digests.md) covers the ticket field.
