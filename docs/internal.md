# Failures `ServiceError.from` maps to `INTERNAL_ERROR`

People read LaconIQ Corridor.

`ServiceError.from` is three methods on `ServiceError` in `Sources/LaconiqCore/Service/ServiceTypes.swift`. A failure becomes `INTERNAL_ERROR` when one of those methods returns `.internalError`. That case's `code` is `INTERNAL_ERROR` and its `exitCode` is `1`. The reason stored on the case is the source error's `localizedDescription`. The description is `INTERNAL_ERROR: ` plus that reason, then ` Next: retry the command. If it keeps failing, quit and start corridor again.`

## `from(driverError:)`

The `default` branch returns `.internalError(reason: driverError.localizedDescription)`. These `DriverError` cases take that branch. Every other `DriverError` case in the switch returns its own service error.

| Case | Reason text |
| --- | --- |
| `unverifiedPlatform(platform:details:)` | `UNVERIFIED: [<platform>] <details>` |
| `elementNotActionable(refId:action:reason:)` | `ELEMENT_NOT_ACTIONABLE: Element '<refId>' cannot perform action '<action>': <reason>` |
| `timeout(operation:)` | `TIMEOUT: Operation '<operation>' timed out.` |
| `internalError(message:)` | `INTERNAL_ERROR: <message>` |
| `unsupportedInputMode(action:reason:)` | `UNSUPPORTED_INPUT_MODE: Action '<action>' cannot be performed using native accessibility. <reason>` |

`UnverifiedAccessibilityDriver` throws `unverifiedPlatform` from `listApplications`, `resolveApplication`, `listWindows`, `captureSnapshot`, `performClick`, `performSetValue`, `performFocus`, `performType`, `performPress`, and `verifyElement`. The details string is the one stored on the driver. When the caller passes no details, that string is `<platform> accessibility adapter is explicitly UNVERIFIED. Next: run LaconIQ Corridor on a Mac.`

`AXElementReader` throws `internalError` when the accessibility walk returns no root. The message is `Failed to construct accessibility tree for application '<name>' (PID: <pid>).`

`MockAccessibilityDriver.captureSnapshot` throws `internalError` when the mock walk returns no root. The message is `Failed to build mock UI tree.`

`AXActionExecutor.performClick` throws `unsupportedInputMode` with action `click` after `AXPress` and `AXConfirm` both fail. The reason is `Element '<refId>' (role: <role>) does not support native AXPress (AXError <press>) or AXConfirm (AXError <confirm>). Coordinate-based pointer events are eliminated by safety policy.`

`elementNotActionable` and `timeout` are cases on `DriverError`, and `errorDescription` has text for both. No source file constructs either case. The `default` branch still maps them.

## `from(refStoreError:)`

The `default` branch returns `.internalError(reason: refStoreError.localizedDescription)`. `ReferenceStoreError.capacityExceeded(maxAllowed:requested:)` is the case that branch covers. Every other `ReferenceStoreError` case in the switch returns its own service error.

The description for `capacityExceeded` is `Session locator capacity exceeded: max <maxAllowed>, requested <requested>.`

`capacityExceeded` is a case on `ReferenceStoreError`, and `errorDescription` has text for it. No source file constructs it. The `default` branch still maps it.

## `from(approvalError:)`

Every case declared on `ApprovalError` has its own arm in this switch, and each of those arms returns its own service error. `@unknown default` returns `.internalError(reason: approvalError.localizedDescription)`. That arm is the approval failure `from(approvalError:)` maps to `INTERNAL_ERROR`.
