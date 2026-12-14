# Locator decode

People read **LaconIQ Corridor**.

`ElementLocator.init(from:)` in `Sources/LaconiqCore/Driver/DriverTypes.swift` decodes one locator object. `ApprovalTicket.init(from:)` calls it for the ticket's `locator` value. `ReferenceStore.readSessionRecord` decodes a `SessionRecord` with `JSONDecoder()`, and each value in `locators` uses the same initializer. That decoder keeps the default key strategy, so the JSON names are the `CodingKeys` case names.

## Keys filled when absent

`decodeIfPresent` returns nil when the key is missing and when the value is JSON null. Six keys then store a fallback. A present value of the declared type is kept.

| JSON key | Stored value |
| --- | --- |
| `processStartTime` | `0.0` |
| `rootKind` | `window` when `windowId` is a string, `application` otherwise |
| `pathIndices` | `[]` |
| `isSecure` | `false` |
| `createdAt` | Unix seconds from `Date()` on that line |
| `expiresAt` | Unix seconds from `Date()` on that line, plus `900` |

```swift
public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.refId = try container.decode(String.self, forKey: .refId)
    self.targetPid = try container.decode(Int32.self, forKey: .targetPid)
    self.bundleId = try container.decodeIfPresent(String.self, forKey: .bundleId)
    self.processStartTime = try container.decodeIfPresent(Double.self, forKey: .processStartTime) ?? 0.0
    self.windowId = try container.decodeIfPresent(String.self, forKey: .windowId)
    let decodedRoot = try container.decodeIfPresent(ElementRootKind.self, forKey: .rootKind)
    self.rootKind = decodedRoot ?? (self.windowId != nil ? .window : .application)
    self.pathIndices = try container.decodeIfPresent([Int].self, forKey: .pathIndices) ?? []
    self.role = try container.decode(String.self, forKey: .role)
    self.subrole = try container.decodeIfPresent(String.self, forKey: .subrole)
    self.identifier = try container.decodeIfPresent(String.self, forKey: .identifier)
    self.titleHash = try container.decodeIfPresent(String.self, forKey: .titleHash)
    self.isSecure = try container.decodeIfPresent(Bool.self, forKey: .isSecure) ?? false
    self.createdAt = try container.decodeIfPresent(Double.self, forKey: .createdAt) ?? Date().timeIntervalSince1970
    self.expiresAt = try container.decodeIfPresent(Double.self, forKey: .expiresAt) ?? (Date().timeIntervalSince1970 + CorridorIdentity.expiryWindow)
}
```

### processStartTime

The fallback is the `Double` `0.0`.

### rootKind

`windowId` is decoded on the line above. A string, including `""`, makes a missing `rootKind` store `window`. A missing `windowId`, or a JSON null `windowId`, leaves that property nil, and a missing `rootKind` stores `application`. Those two strings are the raw values of `ElementRootKind`.

A present `application` is stored as `application`. A present `window` is stored as `window`. A file can pair `application` with a `windowId` string, and a file can pair `window` with no `windowId`. Any other non-null `rootKind` string throws, and the call returns no locator. The same rule is in [Root kind](root-kind.md).

### pathIndices

The fallback is an empty array of `Int`.

### isSecure

The fallback is `false`.

### createdAt

The fallback reads `Date().timeIntervalSince1970` on the `createdAt` line. `??` reads the clock only when that key is absent or null. The number is Unix seconds.

### expiresAt

The fallback reads `Date().timeIntervalSince1970` on the `expiresAt` line and adds `CorridorIdentity.expiryWindow`. That constant is `900`. The addition uses the reading on this line. `createdAt` stays the number stored for `createdAt`. When both keys are absent, each line reads the clock on its own, and `expiresAt` is the second reading plus `900`. `??` reads the clock only when `expiresAt` is absent or null. The 15-minute window is in [Expiry](expiry.md).

## Keys left nil

These five keys use `decodeIfPresent` with no fallback. Absence and JSON null store nil:

- `bundleId`
- `windowId`
- `subrole`
- `identifier`
- `titleHash`

Synthesized encoding omits a nil optional, so a later write leaves the key out. Those omissions are in [Encoding](encoding.md).

## Keys the decoder requires

`refId`, `targetPid`, and `role` use `decode`. A missing key, JSON null, or a value of another type throws, and the call returns no locator. `refId` and `role` are strings. `targetPid` is an `Int32`.

A present value of the wrong type on any key throws the same way. `pathIndices` is an array of `Int`. `processStartTime`, `createdAt`, and `expiresAt` are JSON numbers. `isSecure` is a JSON boolean.
