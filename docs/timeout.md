# Accessibility messaging timeout

LaconIQ Corridor gives one application accessibility element 2 seconds to answer. The call is `AXUIElementSetMessagingTimeout(appElement, 2.0)`. The argument is seconds. Both call sites ignore the return value, so a failure to install the timeout has no message of its own.

The element comes from `AXUIElementCreateApplication`. Apple's function sets the timeout on that object alone. A window or a child is a different object, and these call sites leave that object's timeout unset.

## Where it is set

`AXElementReader.captureSnapshot` in `Sources/LaconiqMacOS/AXElementReader.swift` sets it on the application element before it reads that element's attributes. The comment there is `Set AX messaging timeout (2.0s) to prevent hangs`.

`MacOSAccessibilityDriver.verifyElement` in `Sources/LaconiqMacOS/MacOSAccessibilityDriver.swift` sets it on a new application element for the locator's process id, immediately before the read of `kAXWindowsAttribute`.

## What a caller sees when it fires

A message still outstanding at 2 seconds comes back as a failed Accessibility result. Apple documents that result as `kAXErrorCannotComplete`: messaging failed. These call sites continue on any result other than success. They leave `DriverError.timeout` unused, so the caller sees the snapshot and verification results below.

### Snapshot of the application element

`copyAttribute` turns a failed read into a missing value.

A failed role read is stored as `AXUnknown`. A failed children read leaves that node with no children. A failed enabled read stays true, and a failed focused read stays false. Title, description, identifier, value, actions, and bounds stay empty when their reads fail. `captureSnapshot` still returns the snapshot. `corridor snapshot` and `desktop_snapshot` succeed. The tree carries those fallbacks, and the snapshot has no field that names the timeout.

The two attribute writes just above the walk, `AXEnhancedUserInterface` and `AXManualAccessibility`, also ignore a failed result.

### Snapshot of one window

`corridor snapshot --window <id>` and `desktop_snapshot` with `window` set `SnapshotOptions.targetWindowId`. The window lookup reads `kAXWindowsAttribute` on the application element. When that read fails, `findWindowElement` returns nil and `captureSnapshot` throws `DriverError.windowNotFound`.

The service maps that to `WINDOW_NOT_FOUND`. The message is:

`WINDOW_NOT_FOUND: Window '<windowId>' was not found.`

An empty window list takes this same branch, so this is also what a caller sees when the application has no accessible windows.

A command prints this JSON on standard output:

- `"ok": false`
- `"code": "WINDOW_NOT_FOUND"`
- `"error_code": "WINDOW_NOT_FOUND"`
- `"message"` and `"error"` set to that sentence
- `"exit_code"` and `"exitCode"` set to `3`

Standard error is `[ERROR] ServiceError: ` followed by the same sentence. The process exits `3`.

An MCP `tools/call` returns a JSON-RPC result with `"isError": true`. The text body is JSON with `"ok": false`, `"error": { "code": "WINDOW_NOT_FOUND", "message": "<the sentence>" }`, `"error_code"`, and `"message"`.

### Click, set-value, focus, and type

`verifyElement` uses the 2 second timeout for the windows read. When that read fails, or the window list is empty, it returns a `VerificationOutcome` with status `window_closed` and this reason:

`Target application PID <pid> has no accessible open windows.`

`verifyLiveTargetOrThrow` throws `ServiceError.targetVerificationFailed` with that status and reason. The message is:

`TARGET_VERIFICATION_FAILED: Live UI element failed verification (status: window_closed): Target application PID <pid> has no accessible open windows.`

The command JSON uses code `TARGET_VERIFICATION_FAILED`, that message, and exit code `3`. Standard error is `[ERROR] ServiceError: ` plus the message.

The same check runs after an approval ticket is consumed for click, set-value, focus, or type. On this outcome the ticket is invalidated with the reason sentence, and the caller receives the same `TARGET_VERIFICATION_FAILED` message. Press skips `verifyElement`.

MCP reports code `TARGET_VERIFICATION_FAILED` and that message, with `"isError": true`.

`performClick`, `performSetValue`, `performFocus`, and `performType` call `verifyElement` again. A failed windows read there throws `DriverError.targetVerificationFailed` with the reason sentence only. The service maps that driver error to status `target_verification_failed`, so the message reads `status: target_verification_failed` and keeps the same reason.
