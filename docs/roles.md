# Roles

LaconIQ Corridor reads an element's role and subrole from the macOS accessibility tree. The role is always a string. The subrole is a string, or it is absent.

## Snapshot

`MacOSAccessibilityDriver.captureSnapshot` asks `AXElementReader` to walk the tree. `AccessibilityBridge.captureSnapshot` uses that same reader. The walk starts at the application. When the snapshot names a window id, the walk starts at that window, and a missing window fails with `WINDOW_NOT_FOUND`.

On each element, the reader copies attributes with `AXUIElementCopyAttributeValue` before it copies the value. `AXElementReader.copyAttribute` keeps a value only when the copy succeeds and the value is a string.

- The role comes from `kAXRoleAttribute`. When that copy does not yield a string, LaconIQ Corridor stores `AXUnknown`.
- The subrole comes from `kAXSubroleAttribute`. When that copy does not yield a string, the subrole stays absent.

The same step copies `kAXRoleDescriptionAttribute`, the role description. LaconIQ Corridor uses that string only in the credential-word check, and the snapshot leaves it off the element. The word list is in [Guardrails](guardrails.md).

The role and the subrole are stored on the snapshot node and on the locator. In the snapshot JSON the names are `role` and `subrole`. `role` is always present. `subrole` is omitted when it is absent.

When the role or the subrole is exactly `AXSecureTextField`, the value attribute stays unread and the snapshot value is `[PROTECTED_SECURE_FIELD]`.

## Live check

Click, set-value, focus, and type call `MacOSAccessibilityDriver.verifyElement` before they act. `desktop_verify_state` and `corridor verify` call it too. The check walks the live tree with the locator path, then copies the attributes again.

The live role copy ignores the error code. A missing value, or a value that is not a string, becomes `AXUnknown`. The live role must equal the locator role exactly. A difference returns `target_changed` with the reason `Element role mutated: expected '<stored>', got '<live>'`. An action then fails with `TARGET_VERIFICATION_FAILED` and that reason. `desktop_verify_state` returns `not_completed` with the same reason in its message.

The live subrole is copied only when the locator already has a subrole. The live string must equal that stored subrole. Any other live value returns `target_changed`. The reason is `Element subrole mutated: expected '<stored>', got '<live>'`, and a missing live value is written as `nil`. When the locator has no subrole, this check skips `kAXSubroleAttribute`.

`expected_role` on `desktop_verify_state` runs after that live check succeeds. It tests whether the stored locator role contains `expected_role`, ignoring case. The `role` reported in that result is the stored locator role.

## Find

`desktop_find_elements` and `corridor find` take a snapshot, then match the stored strings. A `role` filter matches when the stored role or the stored subrole contains the text, ignoring case. The result's `role` field is the element's role, and the match reason names that role, including when the subrole was the string that matched. Read `subrole` from the snapshot node.

## Window list

While listing windows, `AppResolver` copies `kAXRoleAttribute` on the application element. Success of that copy is the window's `isAccessible` flag. The copied string is dropped. The flag records whether the application element answered, for the window list.

## Mock

The mock driver copies each fixture node's role and subrole onto the snapshot node and the locator. Its live check compares the fixture role with the locator role. The fixture subrole stays on the snapshot and the locator, and the live check leaves it out of the comparison.

## Other platforms

`UnverifiedAccessibilityDriver` throws `UNVERIFIED` for a snapshot and for the live check. See [What it does not do](limits.md).
