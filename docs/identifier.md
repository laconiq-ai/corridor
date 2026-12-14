# Accessibility identifier

People read **LaconIQ Corridor**.

The accessibility identifier is the string macOS stores on an element as `kAXIdentifierAttribute`. `AXElementReader.walkElement` reads it while building a snapshot. The locator stores that string, after the snapshot length cut, on `ElementLocator.identifier`. `target_digest` includes the stored value. It is the sixth field of `ElementLocator.canonicalTargetString`, and `ApprovalTicket.computeTargetDigest` hashes that whole string.

## Where the snapshot reads it

`walkElement` in [`Sources/LaconiqMacOS/AXElementReader.swift`](../Sources/LaconiqMacOS/AXElementReader.swift) copies attributes before it copies `kAXValueAttribute`. The identifier copy is:

```swift
let rawIdentifier: String? = copyAttribute(element, kAXIdentifierAttribute)
```

`copyAttribute` calls `AXUIElementCopyAttributeValue`. It returns nil when that call is anything other than `.success`, or when the value is not a `String`. A copied empty string stays `""`.

`isSecureField` receives `rawIdentifier` with the role, subrole, description, title, and role description. That check runs before truncation. A keyword that sits only past the length cut can still mark the field secure. The keyword list is in [Attributes](attributes.md).

The walk then stores `truncate(rawIdentifier, maxLength: maxStringLength)`. `maxStringLength` comes from `SnapshotOptions` and defaults to 256. `truncate` returns nil when the input is nil. A string whose `count` is within the length is unchanged. A longer string is `String(str.prefix(maxLength))`. The cut itself is in [Snapshot string length](string-cap.md).

The same truncated string is written onto the `UIElementNode` as `identifier` and onto the `ElementLocator` as `identifier`. The locator is appended before skeleton pruning. A group the skeleton then drops still has that locator, with the identifier on it.

## A later read during verification

`MacOSAccessibilityDriver.verifyElement` reads `kAXIdentifierAttribute` again when `locator.identifier` is non-nil. An empty stored string is non-nil, so that read still runs. A nil stored identifier skips the copy.

The live value is `AXUIElementCopyAttributeValue` cast to `String`, with no `truncate`. It is compared to the stored identifier with `!=`. A mismatch returns `targetChanged`. The reason is `Element identifier mutated: expected '<stored>', got '<live>'`, and the live side is the word `nil` when the copy is not a string. Characters that the snapshot cut off are absent from the stored string, so a live identifier longer than the stored one fails this check.

## What the locator stores

`ElementLocator` in [`Sources/LaconiqCore/Driver/DriverTypes.swift`](../Sources/LaconiqCore/Driver/DriverTypes.swift) has `public let identifier: String?`. The snapshot initializer passes the truncated string. Decoding uses `decodeIfPresent` for the key `identifier`. A missing key becomes nil. `withExpiresAt` copies `identifier` onto the new locator.

A nil identifier and a stored `""` are different values on the locator. Both become an empty field in the canonical string, because that string uses `identifier ?? ""`.

The element JSON key is also `identifier`. A nil value omits the key. An empty string writes the key. That encoding is in [Element JSON](element-json.md).

`DesktopService.queryElements` matches a find filter against `UIElementNode.identifier`, the stored node string, not a fresh attribute copy. `selfHealLocator` appends a candidate when the stored identifier is non-empty and equal to the new locator's `identifier`. When the stored identifier is nil, empty, or unequal, it still appends a candidate whose `titleHash` matches.

### Press tickets

When approval is required, `DesktopService.press` builds a synthetic locator. Its `identifier` is `keyCombo.rawString`, the trimmed combo string from `KeyCombo.parse`. That field is not `kAXIdentifierAttribute`. The press locator still stores that combo string on `identifier`, and the digest field below includes whatever is stored there.

## Mock snapshots

`MockAccessibilityDriver.captureSnapshot` sets `identifier` to `MockElementNode.id`. That property is a `String`, so the mock locator's identifier is non-nil. The mock path does not call `truncate` and does not read `maxStringLength`. `verifyElement` on the mock driver treats a non-nil locator identifier as a required match against `node.id`.

## Whether target_digest includes it

`canonicalTargetString` joins seven fields with `|`:

```text
bundleId|windowId|path|role|subrole|identifier|titleHash
```

`identifier` is the sixth field: the stored string, or empty when nil. `ApprovalTicket.computeTargetDigest` is `DigestEngine.sha256` of that whole string. The hash is 64 lowercase hex characters. `createTicket` stores it as `targetDigest`. Approval JSON and `desktop_get_ticket` expose the same string as `target_digest`.

`createTicket` hashes the locator, then stores `withExpiresAt`. That copy keeps `identifier`, so the stored locator and the hashed string carry the same identifier text.

Characters removed by `truncate` are outside the locator and outside `target_digest`. The untruncated `rawIdentifier` is not hashed. A nil identifier and a stored `""` write the same empty sixth field.

`consumeTicket` hashes the stored locator again and requires the same hex string. The field order and the six other fields are in [Target string](target-string.md). The ticket digest pair is in [Digests](digests.md).
