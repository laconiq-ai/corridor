# Secure decision

People read **LaconIQ Corridor**.

LaconIQ Corridor decides whether a macOS element is secure in `AXElementReader.isSecureField`. `walkElement` makes that call after it has copied six attributes, and before it copies `kAXValueAttribute`.

## Where the call sits

`MacOSAccessibilityDriver.captureSnapshot` and `AccessibilityBridge.captureSnapshot` both call `AXElementReader.captureSnapshot`. Each element is visited by `walkElement` in [`Sources/LaconiqMacOS/AXElementReader.swift`](../Sources/LaconiqMacOS/AXElementReader.swift).

`copyAttribute` calls `AXUIElementCopyAttributeValue`. It returns a string when that call succeeds and the value is a string. A failed copy, or a value that is not a string, returns nil. An empty string stays an empty string.

The walk copies these six, in this order, on every element it visits:

```swift
let role: String = copyAttribute(element, kAXRoleAttribute) ?? "AXUnknown"
let subrole: String? = copyAttribute(element, kAXSubroleAttribute)
let rawIdentifier: String? = copyAttribute(element, kAXIdentifierAttribute)
let rawDesc: String? = copyAttribute(element, kAXDescriptionAttribute)
let rawTitle: String? = copyAttribute(element, kAXTitleAttribute)
let rawRoleDesc: String? = copyAttribute(element, kAXRoleDescriptionAttribute)
```

When the role is `AXWindow` and the walk has no window id yet, `getWindowIdentifier` runs next. Its result is stored as the window id. The secure call still receives the six values from the copies above. When `AXUIElementGetWindow` returns no window id, that helper copies `kAXTitleAttribute` again and hashes it. That second title stays inside the helper. The `title` argument remains `rawTitle`.

The call is:

```swift
let isSecure = isSecureField(
    role: role,
    subrole: subrole,
    identifier: rawIdentifier,
    desc: rawDesc,
    title: rawTitle,
    roleDesc: rawRoleDesc
)
```

Title, description, and identifier are cut to `maxStringLength` after the value step. The decision uses the uncut copies. The role description is used here and is left off the snapshot node. See [Role description](role-description.md).

## Role

`role` is the first input the function reads. The parameter type is `String?`. The walk always passes a string: the copied role, or `AXUnknown` when that copy yields no string.

The comparison is `role == "AXSecureTextField"`. It is exact. When the role is that string, the function returns true. `subrole`, the four text arguments, and `AXElementReader.credentialKeywords` stay unread on that path.

## Subrole

When the role is any other string, the function reads `subrole` and compares it the same way: `subrole == "AXSecureTextField"`. A match returns true. The four text arguments and the keyword list stay unread on that path.

A nil subrole fails that equality. The walk passes nil when `kAXSubroleAttribute` yields no string. There is no fallback such as `AXUnknown`.

## Identifier, description, title, and role description

These four are read only when the role and the subrole both fail the `AXSecureTextField` comparison.

The function takes them in this order: `identifier`, `desc`, `title`, `roleDesc`. The walk passes `rawIdentifier` from `kAXIdentifierAttribute`, `rawDesc` from `kAXDescriptionAttribute`, `rawTitle` from `kAXTitleAttribute`, and `rawRoleDesc` from `kAXRoleDescriptionAttribute`.

Nil values are dropped. Each remaining string is lowercased. The remaining strings are joined with a single space. An empty string is kept, so it still takes a place in that join.

That lowercased text is kept. A second copy replaces each `-` and each `_` with a space. Role and subrole are absent from both copies. They were compared only with `AXSecureTextField`.

## Keyword list

On this same path the function reads `AXElementReader.credentialKeywords`. The set is declared on `AXElementReader` and is not an argument. It holds these strings, written here in the order they appear in the source:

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

For each keyword, hyphens and underscores in that keyword are replaced with spaces. The field is secure when the spaced text contains that spaced keyword, or when the lowercased joined text contains the keyword as stored. `contains` matches a substring, so the keyword can sit inside a longer string. The keywords stay in the spelling stored on the set. The function does not lowercase them again. The lowercased element text is what makes `Password` match `password`.

Any one match returns true. With no match, the function returns false. When all four strings are nil, the joined text is empty and the keyword list matches nothing, so the result is false.

## After the call returns

`walkElement` stores the boolean on `ElementLocator.isSecure`.

When the call returns true, `value` is the full string `[PROTECTED_SECURE_FIELD]`. `kAXValueAttribute` stays unread.

When the call returns false, `walkElement` copies `kAXValueAttribute`. That copy is the first read of the value attribute. A string is cut to `maxStringLength`. When that copy yields no string, the walk copies `kAXValueAttribute` again and stores a number's `stringValue`. When neither copy yields a string or a number, `value` is absent.

Enabled, focused, action names, position, size, and children are copied after this value step, under the same rules as any other element. They are not arguments to `isSecureField`.

See [Secure fields](secure-fields.md) and [Attributes](attributes.md).

## Mock

`MockElementNode.toUINode` uses the fixture `isSecure` flag or a subrole of `AXSecureTextField`. The mock does not call `AXElementReader.isSecureField`.
