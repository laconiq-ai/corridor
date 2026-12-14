# Systems other than macOS

LaconIQ Corridor defines this driver in `Sources/LaconiqCore/Driver/CrossPlatformStubs.swift`. The class is `UnverifiedAccessibilityDriver`.

`MacOSAccessibilityDriver` runs on macOS. A build for any other operating system compiles `UnverifiedAccessibilityDriver` from that file. This repository has no Windows or Linux driver. LaconIQ Corridor runs on macOS today.

On a target other than macOS, `Sources/laconiq-corridor/main.swift` and `Sources/laconiq-corridor/MCPServer.swift` construct `UnverifiedAccessibilityDriver(platformName: "Unknown")`. The package platform in `Package.swift` is macOS 13. The behavior below is that construction, as `UnverifiedAccessibilityDriver` implements it.

## What the driver returns

The platform name is `Unknown`. The call passes no details string, so the stored details are:

`Unknown accessibility adapter is explicitly UNVERIFIED. Next: run LaconIQ Corridor on a Mac.`

`allowPhysicalKeyboard` is false.

`checkPermissions(promptIfNeeded:)` returns one status for both values of `promptIfNeeded`:

| Field | Value |
| --- | --- |
| `isGranted` | false |
| `canPrompt` | false |
| `state` | `denied` |
| `platform` | `Unknown` |
| `osVersion` | `unknown` |
| `architecture` | `unknown` |
| `statusDescription` | `UNVERIFIED: Unknown accessibility permissions unverified. Next: run LaconIQ Corridor on a Mac.` |

`checkPermissions` uses the `DriverPermissionStatus` initializer that takes `isGranted`, `canPrompt`, `statusDescription`, and `platform`. That initializer sets `state` to `denied` when `isGranted` is false, and it fills `osVersion` and `architecture` with `unknown`.

## What each operation throws

These methods throw `DriverError.unverifiedPlatform` with the stored platform name and details:

- `listApplications()`
- `resolveApplication(query:)`
- `listWindows()`
- `captureSnapshot(app:options:)`
- `performClick(locator:)`
- `performSetValue(locator:value:)`
- `performFocus(locator:)`
- `performType(locator:text:options:)`
- `performPress(combo:targetApp:targetWindow:)`
- `verifyElement(locator:)`

`errorDescription` formats that error as:

`UNVERIFIED: [Unknown] Unknown accessibility adapter is explicitly UNVERIFIED. Next: run LaconIQ Corridor on a Mac.`

`performType` and `performPress` throw that error with `allowPhysicalKeyboard` false and with `allowPhysicalKeyboard` true.

A caller that passes another platform name and omits details gets the same sentences with that name in place of `Unknown`. The executable passes `Unknown`.

The same driver is named in [What it does not do](limits.md).
