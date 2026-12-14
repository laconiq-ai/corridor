# Digest hex

People read **LaconIQ Corridor**.

`DigestEngine.sha256` in [`Sources/LaconiqCore/Persistence/ApprovalStore.swift`](../Sources/LaconiqCore/Persistence/ApprovalStore.swift) takes one `String` and returns the hex text of that digest. This page records the encoding. The function stays as it is.

## Input text

`sha256` copies the input with `Array(input.utf8)`. `input.utf8` is the UTF-8 code units of the Swift string, and those bytes are the message that is hashed. The bit length written into the padding is `UInt64(bytes.count) * 8`, which counts that UTF-8 sequence.

## Hex case

The return is this format:

```swift
return String(format: "%08x%08x%08x%08x%08x%08x%08x%08x", h0, h1, h2, h3, h4, h5, h6, h7)
```

The conversion character is `x`. That specifier writes unsigned hexadecimal, and the letters it uses are `a` through `f`. The eight arguments are the `UInt32` words `h0`, `h1`, `h2`, `h3`, `h4`, `h5`, `h6`, and `h7`, in that order.

## Length

Each conversion is `%08x`. The `0` flag and the width `8` pad a word on the left with zeros until it is eight digits. A `UInt32` word is at most `ffffffff`, eight hex digits, so each conversion is eight characters. The format string places the eight conversions one after another. The returned string is 64 characters, for an empty input and for any longer string.

Callers that store this string on a ticket are in [docs/digests.md](digests.md). The audit line hash that uses the same function is in [docs/audit-hash.md](audit-hash.md).
