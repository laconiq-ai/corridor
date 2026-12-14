# When the accessibility role is missing

LaconIQ Corridor stores the role string `AXUnknown` when a macOS accessibility element yields no role string. Find compares that stored string with a case-insensitive substring test. Verify compares a fresh live read with `AXUnknown` for exact equality, then compares an expected role as a substring of the stored `AXUnknown`.

## Where `AXUnknown` is stored

`AXElementReader.walkElement` in `Sources/LaconiqMacOS/AXElementReader.swift` copies attributes before it copies the element value. The role copy is `kAXRoleAttribute`, through `AXElementReader.copyAttribute`.

`copyAttribute` calls `AXUIElementCopyAttributeValue`. It returns a string when that call succeeds and the value is a string. An empty string comes back as an empty string, and the walk stores that empty string.

When `copyAttribute` returns nil, the walk assigns this fallback:

`let role: String = copyAttribute(element, kAXRoleAttribute) ?? "AXUnknown"`

That assignment covers a missing attribute, a failed copy, and a value that is not a string.

The same `role` value is stored in both places the later commands read:

- `UIElementNode.role` on the snapshot node
- `ElementLocator.role` on the locator

The snapshot JSON field is `role`. A node that took the fallback has `"role": "AXUnknown"`.

The subrole is copied from `kAXSubroleAttribute` in the same step. A nil subrole stays nil. The fallback string is only the role.

## How find compares `AXUnknown`

`corridor find` and the MCP tool `desktop_find_elements` capture a snapshot, then call `DesktopService.queryElements` in `Sources/LaconiqCore/Service/DesktopService.swift`. The walk uses the role already stored on each node.

The role filter is `--role` or `-r` on the command, and `role` on the tool. `queryElements` runs the role test when `criteria.role` is set.

A node matches when either expression is true:

- `node.role.localizedCaseInsensitiveContains(targetRole)`
- `node.subrole?.localizedCaseInsensitiveContains(targetRole) == true`

For a stored role of `AXUnknown`, the first expression is true when `AXUnknown` contains the filter, ignoring case. The filters `AXUnknown`, `axunknown`, `unknown`, and `AX` match the role. The filter `button` leaves that expression false. A subrole that contains the filter still matches the node. The recorded reason names the role in either case: `role 'AXUnknown'`. The result field `role` is `AXUnknown`. A role match adds `0.2` to the score.

When `criteria.role` is absent, `queryElements` skips the role test. Title, description, value, identifier, focus, and enabled tests still apply. `corridor find` and `desktop_find_elements` leave focus and enabled unset, so those two tests stay idle.

An empty filter is contained in `AXUnknown`, so a role filter of `""` matches this role.

## How verify compares `AXUnknown`

`corridor verify` and `desktop_verify_state` call `DesktopService.verifyState`. After the session returns a locator, the driver runs `verifyElement`. The expected-role test runs after that live check reports the element verified.

### Live role, exact

`MacOSAccessibilityDriver.verifyElement` in `Sources/LaconiqMacOS/MacOSAccessibilityDriver.swift` copies `kAXRoleAttribute` on the element at the locator path. The error code from `AXUIElementCopyAttributeValue` is discarded. The live role is:

`let liveRole = (liveRoleVal as? String) ?? "AXUnknown"`

A missing value, or a value that is not a string, is `AXUnknown`. The check is `liveRole != locator.role`. The two strings must be equal, character for character.

A locator that stored `AXUnknown` passes this step when the live copy also yields `AXUnknown`. Any other live string returns status `target_changed` and this reason:

`Element role mutated: expected 'AXUnknown', got '<live>'.`

`verifyState` returns `not_completed` for that result. The message is:

`Target element '<ref>' live verification failed: Element role mutated: expected 'AXUnknown', got '<live>'.`

`verified_state.status` is `target_changed`.

A passed live check sets `verified_state` to `status` `live` and `role` `AXUnknown`, the role stored on the locator.

### Expected role, substring

When `expected_role` is set, `verifyState` tests the stored locator role:

`locator.role.localizedCaseInsensitiveContains(expectedRole)`

The expected text has to occur inside `AXUnknown`, ignoring case. `AXUnknown`, `unknown`, and `ax` pass. `AXButton` fails. A failure returns `not_completed` with this message:

`Element '<ref>' state mismatch: role expected '<expected>', actual 'AXUnknown'`

`verified_state` on that failure still has `status` `live` and `role` `AXUnknown`.

The command flag is `--expected-role`. The tool reads `expected_role`, and also `expectedRole`.

## Mock fixtures and other platforms

`MockElementNode.role` is the string supplied with the fixture. `MockAccessibilityDriver` copies that string onto the snapshot node and the locator. Its `verifyElement` compares with `node.role != locator.role`. A fixture whose role is `AXUnknown` takes the same find substring test, because find calls `queryElements` on the stored tree. The mock live check is exact equality of the fixture role and the locator role.

`UnverifiedAccessibilityDriver` in `Sources/LaconiqCore/Driver/CrossPlatformStubs.swift`, used on systems other than macOS, throws `DriverError.unverifiedPlatform` from `captureSnapshot` and `verifyElement` and leaves no role string stored.
