# Target string

People read **LaconIQ Corridor**.

`ElementLocator.canonicalTargetString` in [`Sources/LaconiqCore/Driver/DriverTypes.swift`](../Sources/LaconiqCore/Driver/DriverTypes.swift) builds the string that `ApprovalTicket.computeTargetDigest` passes to `DigestEngine.sha256`. The property comment calls it the canonical delimited string for SHA-256 target digest generation. The hash functions stay as they are. This page records the field order inside that string, and the locator fields the string leaves out.

## Field order

```swift
public var canonicalTargetString: String {
    let pathStr = pathIndices.map(String.init).joined(separator: "/")
    return "\(bundleId ?? "")|\(windowId ?? "")|\(pathStr)|\(role)|\(subrole ?? "")|\(identifier ?? "")|\(titleHash ?? "")"
}
```

The order is the order of that interpolation. Seven fields, joined by `|`. Each field's characters are copied as stored, including a `|` or `/` that already sits inside a field.

| Position | Field | Written as |
| --- | --- | --- |
| 1 | `bundleId` | the stored string, or empty when nil |
| 2 | `windowId` | the stored string, or empty when nil |
| 3 | path | `pathIndices` via `String.init`, joined with `/` |
| 4 | `role` | the stored string |
| 5 | `subrole` | the stored string, or empty when nil |
| 6 | `identifier` | the stored string, or empty when nil |
| 7 | `titleHash` | the stored string, or empty when nil |

`?? ""` replaces nil. A stored empty string is already an empty field. The six `|` separators stay, so an empty field still occupies its position.

`String.init` writes each path integer in decimal, with no spaces and no leading zeros. The pieces are joined with `/`. `[0, 2]` is `0/2`. `[0, 0]` is `0/0`. `[10]` is `10`. An empty `pathIndices` is an empty third field, with no slash. The path integers themselves are in [docs/element-path.md](element-path.md).

`role` is a `String` on the locator, so the fourth field is that stored value.

The seventh field is the stored `titleHash`. The property copies those characters into the string. How that stored value is produced is in [docs/title-hash.md](title-hash.md).

The locator stores its properties in a different order: `refId`, `targetPid`, `bundleId`, `processStartTime`, `windowId`, `rootKind`, `pathIndices`, `role`, `subrole`, `identifier`, `titleHash`, `isSecure`, `createdAt`, `expiresAt`. JSON key order on a ticket file follows the encoder. The canonical string uses the seven-field order above.

## Locator fields left out

These `ElementLocator` fields are outside the string:

- `refId`
- `targetPid`
- `processStartTime`
- `rootKind`
- `isSecure`
- `createdAt`
- `expiresAt`

`withExpiresAt` returns a copy that changes `expiresAt` and keeps the other locator fields, including `titleHash`. The comment on that method says the target digest ignores `expiresAt`.

The element value, description, and bounds are outside the locator and outside the string. The ticket action, session, caller, and space are outside it. `computeTargetDigest` hashes this string. The other digest, `arguments_digest`, is in [docs/digests.md](digests.md).

`MacOSAccessibilityDriver.verifyElement` returns `VerificationOutcome.match` with `digest` set to this string. `MockAccessibilityDriver.verifyElement` returns `VerificationOutcome.valid` with the same string. Those outcome fields hold the canonical string. The ticket field `targetDigest` holds `DigestEngine.sha256` of that string.

## A stored click

[`Fixtures/mock/approvals/ticket-mock-click-save-pending.json`](../Fixtures/mock/approvals/ticket-mock-click-save-pending.json) stores a locator with `bundleId` `com.laconiq.mock.editor`, `windowId` `win_1`, `pathIndices` `[0, 0]`, `role` `AXButton`, `identifier` `btn_save`, and `titleHash` `000000017c8c3f34`. The file has no `subrole` key, so that field decodes as nil.

The canonical string is:

```text
com.laconiq.mock.editor|win_1|0/0|AXButton||btn_save|000000017c8c3f34
```

| Position | Field | Text |
| --- | --- | --- |
| 1 | `bundleId` | `com.laconiq.mock.editor` |
| 2 | `windowId` | `win_1` |
| 3 | path | `0/0` |
| 4 | `role` | `AXButton` |
| 5 | `subrole` | empty |
| 6 | `identifier` | `btn_save` |
| 7 | `titleHash` | `000000017c8c3f34` |

The empty fifth field sits between `AXButton` and `btn_save`. The last field is the stored `titleHash`. The file's `targetDigest` is `bb41438f2ab8eb461d20fc4314077a3391481c691570be53cf340c9fa5412489`.

The same locator still holds the fields the string leaves out: `refId` `@s1:e3`, `targetPid` `1001`, `processStartTime` `1730000000`, `rootKind` `window`, `isSecure` `false`, `createdAt` `1796000000`, and `expiresAt` `4102444800`.
