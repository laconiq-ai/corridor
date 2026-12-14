# Credential keywords

People read **LaconIQ Corridor**.

LaconIQ Corridor keeps one credential keyword list, `AXElementReader.credentialKeywords`. `AXElementReader.isSecureField` compares each keyword with the steps below.

## The strings

The declaration holds these strings. The bullets follow the order of the literals in the source:

- `password`
- `passcode`
- `secret`
- `token`
- `ssn`
- `api_key`
- `apikey`
- `api-key`
- `api key`
- `pin`
- `credential`
- `social security`
- `social_security`

`AXElementReader.credentialKeywords` is in [`Sources/LaconiqMacOS/AXElementReader.swift`](../Sources/LaconiqMacOS/AXElementReader.swift). The declaration is a `Set<String>`. The stored spelling is the spelling in the list above.

## When the list is compared

`isSecureField` returns true before it reads the list when `role == "AXSecureTextField"` or `subrole == "AXSecureTextField"`. The `==` comparison is exact. `||` tests `role` first, and tests `subrole` when the role comparison is false. The keyword steps below run when both comparisons are false.

## The text under the keyword

The four text arguments are `identifier`, `desc`, `title`, and `roleDesc`, in that order. `compactMap` drops nils. Each remaining string goes through `lowercased()`. Those strings are joined with one space. The join is `combined`. An empty string is kept. The join inserts a space on each side of it. When all four arguments are nil, `combined` is empty.

`normalized` is a copy of `combined` in which every `-` has been replaced with a space and then every `_` has been replaced with a space. The call is `replacingOccurrences`. Characters other than `-` and `_` stay in place. A space that was already there stays, and a run of spaces stays a run of spaces.

`role` and `subrole` are compared with `AXSecureTextField`. They are absent from `combined` and from `normalized`.

## How a keyword matches

For one stored keyword, the function builds a spaced copy by the same replacement: every `-` becomes a space, then every `_` becomes a space. That copy is `normalizedKw`. The second check uses the set member as stored. `lowercased()` has already run on the element text, so a title `Password` is `password` inside `combined` and matches the stored keyword `password`.

The keyword matches when this expression is true:

```swift
normalized.contains(normalizedKw) || combined.contains(kw)
```

`contains` looks for a contiguous substring. The search is case-sensitive. A keyword matches inside a longer word: text that contains the characters `pin` in a row matches the keyword `pin`.

The spaced copies of `api_key`, `api-key`, and `api key` are all `api key`. Any of those three keywords matches when `normalized` contains `api key`. The second check still looks for the stored spelling in `combined`, so `api_key` matches lowercased text that contains `api_key`, and `api-key` matches lowercased text that contains `api-key`.

`apikey` is seven letters, and its spaced copy is those same seven letters. It matches when the text contains `apikey`. `apikey` and `api key` are different substrings, so each matches its own spelling.

`social_security` and `social security` share the spaced copy `social security`.

A keyword that contains a space can match across two of the four fields. The join places one space between those fields, which is the space inside `social security` and inside `api key`.

The replacement leaves a space where `-` or `_` stood. A match for `password` requires the contiguous letters `password`. Lowercased text `pass-word` is still `pass-word` in `combined`, and it is `pass word` in `normalized`.

`credentialKeywords.contains` returns true when the closure returns true for any keyword. A `Set` walks in an undefined order. The bullets above are the source order of the literals. When every keyword leaves the expression false, `isSecureField` returns false. An empty `combined` matches no keyword in the list, so the result is false.

## What is passed in

`walkElement` calls `AXElementReader.isSecureField` with `rawIdentifier`, `rawDesc`, `rawTitle`, and `rawRoleDesc`. Those are the copies from `kAXIdentifierAttribute`, `kAXDescriptionAttribute`, `kAXTitleAttribute`, and `kAXRoleDescriptionAttribute`. The call uses those copies before `truncate` runs, so a keyword past `maxStringLength` still matches. Title, description, and identifier on the snapshot node are cut after the call. The role description is an argument to this comparison and is left off the snapshot node. The call is before any read of `kAXValueAttribute`.

See [Secure decision](secure-decision.md) and [Secure fields](secure-fields.md).
