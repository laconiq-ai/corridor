# Role description

People read **LaconIQ Corridor**.

LaconIQ Corridor reads a macOS element's role description during a snapshot walk. The string is an input to the secure-field check. The walk stores the boolean result of that check on the locator. The role description string itself is kept on neither the locator nor the snapshot element.

## Where it is read

`MacOSAccessibilityDriver.captureSnapshot` and `AccessibilityBridge.captureSnapshot` both call `AXElementReader.captureSnapshot`. Each element is visited by `AXElementReader.walkElement` in [`Sources/LaconiqMacOS/AXElementReader.swift`](../Sources/LaconiqMacOS/AXElementReader.swift).

Before any copy of `kAXValueAttribute`, the walk copies the role, the subrole, the identifier, the description, the title, and the role description. The role description copy is:

```swift
let rawRoleDesc: String? = copyAttribute(element, kAXRoleDescriptionAttribute)
```

`copyAttribute` calls `AXUIElementCopyAttributeValue`. It returns a string when that call succeeds and the value is a string. A failed copy, or a value that is not a string, leaves `rawRoleDesc` nil. An empty string stays an empty string. There is no fallback such as `AXUnknown`, and this string is not cut to `maxStringLength`.

`walkElement` passes `rawRoleDesc` to `AXElementReader.isSecureField` as `roleDesc`, together with the role, the subrole, and the raw identifier, description, and title. A role or subrole of exactly `AXSecureTextField` is secure on its own. Otherwise `isSecureField` lowercases the identifier, the description, the title, and the role description, drops any nil, and joins the rest with a space. Hyphens and underscores in that text, and in each keyword, are replaced with spaces. A keyword matches when the normalized text contains the normalized keyword, or when the lowercased text contains the keyword as written. The list is `AXElementReader.credentialKeywords`, written out in [Secure fields](secure-fields.md).

That copy runs for every element the walk visits, including an element whose role or subrole is already `AXSecureTextField`.

The same attribute is not copied again later. `MacOSAccessibilityDriver.verifyElement` copies `kAXRoleAttribute`. It copies `kAXSubroleAttribute`, `kAXIdentifierAttribute`, and `kAXTitleAttribute` when the locator already stored the matching field. Its attribute list has no `kAXRoleDescriptionAttribute`. `AppResolver` copies `kAXRoleAttribute` while listing windows, and drops that string. It does not copy the role description.

## Locator and snapshot element

`ElementLocator` in [`Sources/LaconiqCore/Driver/DriverTypes.swift`](../Sources/LaconiqCore/Driver/DriverTypes.swift) stores `role`, `subrole`, `identifier`, `titleHash`, and `isSecure`. It has no role-description property and no coding key for one. `walkElement` passes `isSecure`, the boolean from `isSecureField`, into `ElementLocator`. It does not pass `rawRoleDesc`. `canonicalTargetString` joins `bundleId`, `windowId`, the path, `role`, `subrole`, `identifier`, and `titleHash`. The role description is absent from that string, so it is absent from `target_digest`.

`UIElementNode` in [`Sources/LaconiqCore/Models/UIModels.swift`](../Sources/LaconiqCore/Models/UIModels.swift) stores `role`, `subrole`, `title`, `value`, `description`, `identifier`, `bounds`, `is_enabled`, `is_focused`, `actions`, and `children`. It has no role-description property. `walkElement` builds that node without `rawRoleDesc`. The snapshot JSON therefore has no role-description key. When `isSecure` is true, `value` is the full string `[PROTECTED_SECURE_FIELD]` and `kAXValueAttribute` stays unread. That placeholder is the snapshot's record of the check. The role description that contributed to the check ends with the local `rawRoleDesc`.

## Mock and other platforms

`MockElementNode` has no role description. Its snapshot node and its locator are built from the fixture role, subrole, title, value, description, identifier, and `isSecure`. The mock does not run `AXElementReader.isSecureField`.

Other systems use `UnverifiedAccessibilityDriver`, which reads no role description. See [What it does not do](limits.md).

See also [Roles](roles.md), [Attributes](attributes.md), and [Element JSON](element-json.md).
