# Permissions

People read **LaconIQ Corridor**.

`corridor permissions` and the MCP tool `desktop_permissions` both call `DesktopService.permissions`, which calls `checkPermissions` on the active driver. The result is a `DriverPermissionStatus`.

## What you run

From a terminal:

```sh
corridor permissions
corridor permissions --prompt
```

`--prompt` is the permissions flag. It sets `promptIfNeeded` to true. With the flag omitted, the command checks with `promptIfNeeded` false.

`desktop_permissions` takes one optional boolean, `promptIfNeeded`. The tool text says the value defaults to false, and the server uses false when the argument is missing. Set it true to ask macOS to show the system prompt when control is not trusted. The tool is marked read-only.

```json
{"promptIfNeeded": true}
```

`DesktopService.permissions(promptIfNeeded:)` defaults that parameter to true, and the zero-argument `permissions()` helper also prompts. `corridor permissions` and `desktop_permissions` pass an explicit value, so those Swift defaults stay off this path. Both commands prompt only when you ask.

`corridor status`, `corridor doctor`, and `desktop_status` call `status` with `promptIfNeeded` false.

## Fields

On the Mac driver and the mock driver, `desktop_permissions` returns the driver value: `state`, `isGranted`, `canPrompt`, `platform`, `osVersion`, `architecture`, and `guidance`.

The terminal command prints a smaller object. `accessibility` is the word `granted` when `isGranted` is true and the word `denied` when `isGranted` is false. `guidance` is the driver's guidance string. The process exits `0` when `isGranted` is true and exits `4` when `isGranted` is false.

`DriverPermissionStatus.State` has four raw values: `granted`, `denied`, `not_determined`, and `unsupported`. The checks below write `granted` or `denied`. `not_determined` and `unsupported` have no writer in `checkPermissions`.

`canPrompt` says whether a prompt can be shown. It is separate from whether this call asked macOS to show one.

## Granted

On a Mac, `MacOSAccessibilityDriver` reads `AXIsProcessTrusted()`. A trusted process returns:

| Field | Value |
| --- | --- |
| state | `granted` |
| isGranted | true |
| canPrompt | false |
| platform | `macos` |
| architecture | `arm64` |
| guidance | `Accessibility control is trusted.` |

`osVersion` is `ProcessInfo.processInfo.operatingSystemVersionString`.

A trusted process skips the prompt option. `--prompt` and `promptIfNeeded` true still return granted, and `canPrompt` stays false. The terminal prints `accessibility` `granted` and exits `0`.

## Denied

An untrusted Mac process returns:

| Field | Value |
| --- | --- |
| state | `denied` |
| isGranted | false |
| canPrompt | true |
| platform | `macos` |
| architecture | `arm64` |
| guidance | `Accessibility control is not trusted. Next: turn on the app that starts LaconIQ Corridor in System Settings → Privacy & Security → Accessibility, then retry.` |

`osVersion` is the same process string as a granted result. The terminal prints `accessibility` `denied` and exits `4`.

`canPrompt` is true because trust is missing, so a prompt can be shown. This call shows it when the caller asked.

`corridor permissions --prompt`, and `desktop_permissions` with `promptIfNeeded` true, call `AXIsProcessTrustedWithOptions` with `kAXTrustedCheckOptionPrompt` set true. macOS shows the Accessibility prompt. A trusted return from that call is a granted result, and `canPrompt` is false. An untrusted return stays denied, and `canPrompt` stays true.

With the prompt flag left false, the driver calls `AXIsProcessTrusted()` and leaves the prompt option unset. `canPrompt` is still true.

## Unverified

A non-Mac executable uses `UnverifiedAccessibilityDriver` with platform name `Unknown`. `main.swift` selects that driver when the build is outside macOS.

`checkPermissions` ignores `promptIfNeeded`. It returns `isGranted` false and `canPrompt` false. The convenience initializer stores `state` `denied` for that `isGranted` value. The guidance string carries the word `UNVERIFIED`. For the executable's `Unknown` driver it is:

`UNVERIFIED: Unknown accessibility permissions unverified. Next: run LaconIQ Corridor on a Mac.`

| Field | Value |
| --- | --- |
| state | `denied` |
| isGranted | false |
| canPrompt | false |
| platform | `Unknown` |
| osVersion | `unknown` |
| architecture | `unknown` |
| guidance | `UNVERIFIED: <platform> accessibility permissions unverified. Next: run LaconIQ Corridor on a Mac.` |

A prompt cannot be shown. `canPrompt` stays false when the caller passed `--prompt` or `promptIfNeeded` true.

The terminal prints `accessibility` `denied`, because that word follows `isGranted`. The guidance string is what marks the result unverified. The exit code is `4`. `desktop_permissions` returns `state` `denied` together with that `UNVERIFIED` guidance.

## Mock

`--mock` selects `MockAccessibilityDriver`. A new mock starts granted.

| Field | Value |
| --- | --- |
| state | `granted` |
| isGranted | true |
| canPrompt | false |
| platform | `mock` |
| osVersion | `1.0` |
| architecture | `arm64` |
| guidance | `Permission granted.` |

`corridor permissions --mock` takes that granted path. The terminal prints `accessibility` `granted` and exits `0`.

A test can set the simulated grant to false. That result uses `state` `denied`, `isGranted` false, and this guidance:

`UNVERIFIED: Permissions unverified or denied. Next: run without --mock on a Mac, then turn on accessibility control if macOS asks.`

On that denied mock result, `canPrompt` is true when this call set `promptIfNeeded`, and false when the flag was left false. The mock does not call macOS, so it shows no system prompt.
