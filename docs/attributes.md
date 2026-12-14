# Attributes

LaconIQ Corridor takes a macOS snapshot in `AXElementReader.captureSnapshot`. `MacOSAccessibilityDriver.captureSnapshot` and `AccessibilityBridge.captureSnapshot` both call that method. Each element is read in `walkElement`, through `AXUIElementCopyAttributeValue`.

On a secure field, the walk leaves `kAXValueAttribute` unread. The element's `value` is `[PROTECTED_SECURE_FIELD]`. Role, subrole, identifier, description, title, role description, enabled, and focused are still copied on that field. Position, size, and children are still copied when the snapshot would copy them on any element.

## Before the walk

The reader sets a 2 second accessibility messaging timeout on the application element. It writes `AXEnhancedUserInterface` and `AXManualAccessibility` on that element so Chromium and Electron web views can appear in the tree.

## Attributes copied on every element

`walkElement` copies these first, and `isSecureField` uses them to decide whether the field is secure:

- `kAXRoleAttribute` is stored as `role`. When the copy yields no string, the role is `AXUnknown`.
- `kAXSubroleAttribute` is stored as `subrole`. When the copy yields no string, `subrole` is absent.
- `kAXIdentifierAttribute` is stored as `identifier`, cut to `maxStringLength` (default 256).
- `kAXDescriptionAttribute` is stored as `description`, cut to `maxStringLength`.
- `kAXTitleAttribute` is stored as `title`, cut to `maxStringLength`. A non-empty title is hashed for the locator before that cut.
- `kAXRoleDescriptionAttribute` is used in the secure-field check. The snapshot leaves the role description off the node.

After the value step, the same element still gets:

- `kAXEnabledAttribute`, stored as `is_enabled`. When the copy yields no value, the stored value is true.
- `kAXFocusedAttribute`, stored as `is_focused`. When the copy yields no value, the stored value is false.

Action names are copied with `AXUIElementCopyActionNames` and stored as `actions`.

When the role is `AXWindow` and the walk has no window id yet, `getWindowIdentifier` calls `AXUIElementGetWindow`. When that call returns no window id, the reader copies `kAXTitleAttribute` again and uses `w-title-<hash>`.

`skeleton` can drop an empty `AXGroup` or `AXGenericElement` after these copies, when the depth is greater than 1 and the node has no actions, no title, no value, and no children. The attribute copies have already run.

## `kAXValueAttribute`

`isSecureField` runs on the six attributes above, before any copy of `kAXValueAttribute`.

The field is secure when the role or the subrole is exactly `AXSecureTextField`. It is also secure when the identifier, description, title, or role description contains a keyword from `AXElementReader.credentialKeywords`. Those four strings are lowercased and joined with a space. Hyphens and underscores in that text, and in each keyword, are replaced with spaces. A keyword matches when the normalized text contains the normalized keyword, or when the lowercased text contains the keyword as written. The keywords are:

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

When `isSecureField` returns true, `walkElement` stores `[PROTECTED_SECURE_FIELD]` in `value` and leaves `kAXValueAttribute` unread. The placeholder is the full string. It is not cut to `maxStringLength`.

When `isSecureField` returns false, the reader copies `kAXValueAttribute`. A string is cut to `maxStringLength` and stored as `value`. When that copy yields no string, the reader copies `kAXValueAttribute` again and stores a number's `stringValue`. When neither copy yields a string or a number, `value` is absent.

`ElementLocator.isSecure` stores that judgment.

## Bounds, children, and a named window

`SnapshotOptions.includeBounds` defaults to true. When it is true, `getPosition` copies `kAXPositionAttribute`. When that copy yields a point, `getSize` copies `kAXSizeAttribute`. `bounds` is stored, with `x`, `y`, `width`, and `height`, when both copies succeed. When `includeBounds` is false, the walk leaves `kAXPositionAttribute` and `kAXSizeAttribute` unread. A secure field uses this same rule, so a default snapshot still copies position and size on that field.

`kAXChildrenAttribute` is copied when the element counter is still below `maxElementCount` and the depth is still below `maxDepth`. At either limit, the walk leaves `kAXChildrenAttribute` unread. A secure field uses this same rule.

When `targetWindowId` is set, `findWindowElement` copies `kAXWindowsAttribute` on the application element, then identifies windows until one id matches. That identification copies `kAXTitleAttribute` when `AXUIElementGetWindow` returns no window id. With no `targetWindowId`, the walk starts at the application element and leaves `kAXWindowsAttribute` unread.

See [Secure fields](secure-fields.md) and [Snapshot](snapshot.md).
