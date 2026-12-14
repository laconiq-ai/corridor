# Secure fields

LaconIQ Corridor masks a secure field in a snapshot. The element's `value` is `[PROTECTED_SECURE_FIELD]`.

## What counts as secure

`AXElementReader.isSecureField` runs before any read of `kAXValueAttribute`.

The role or the subrole `AXSecureTextField` is secure. The comparison is exact.

Otherwise the identifier, description, title, and role description are lowercased and joined with a space. Hyphens and underscores in that text, and in each keyword, are replaced with spaces. A keyword matches when the normalized text contains the normalized keyword, or when the lowercased text contains the keyword as written. The list is `AXElementReader.credentialKeywords`:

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

Matching uses `contains`, so a title that includes `pin` matches `pin`.

## What a snapshot returns

`walkElement` reads the role, subrole, identifier, description, title, and role description first.

For a secure element, `value` is the full string `[PROTECTED_SECURE_FIELD]`. `walkElement` leaves `kAXValueAttribute` unread. Title, description, and identifier are still copied and then truncated to the snapshot `maxStringLength`. The role description is used for the keyword check only.

For every other element, a string from `kAXValueAttribute` is truncated to `maxStringLength`. A number becomes its `stringValue`. With neither, `value` is absent.

`ElementLocator.isSecure` stores that judgment. `UIElementNode` carries the placeholder in `value`. `DesktopService.snapshot` saves the locators and returns the tree. `desktop_snapshot` is that tree. `desktop_find_elements` matches its `value` argument against the same field, so a search sees the placeholder. A snapshot diff compares those `value` strings.

`MacOSAccessibilityDriver.captureSnapshot` and `AccessibilityBridge.captureSnapshot` both call `AXElementReader.captureSnapshot`.

## The mock

`MockElementNode.toUINode` sets `value` to `[PROTECTED_SECURE_FIELD]` when `isSecure` is true or the subrole is `AXSecureTextField`. The mock locator uses that same pair. Keyword matching stays on the macOS reader.

The sample editor field keeps `super_secret_password` on the node, with subrole `AXSecureTextField` and `isSecure` true. Its snapshot `value` is `[PROTECTED_SECURE_FIELD]`.

## After the snapshot

`AXActionExecutor.performSetValue` writes a new string through `kAXValueAttribute`. On success the message is `Successfully set value on element '<refId>'.` Metadata on that result is the ref id and the role.

`desktop_verify_state` checks `expected_role` against the locator role. The live field text stays out of the verify result.

Audit records use `[REDACTED]` when an argument name is sensitive. The snapshot mask remains `[PROTECTED_SECURE_FIELD]`.
