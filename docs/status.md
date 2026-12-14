# Status and permissions

People read **LaconIQ Corridor**.

`desktop_status` and `corridor status` report the platform, the architecture string, the OS version string, and whether accessibility control is trusted. `desktop_permissions` and `corridor permissions` read that same trust bit. `corridor permissions --prompt`, and `desktop_permissions` with `promptIfNeeded` true, can ask macOS to show the Accessibility prompt when control is not trusted.

Both tools are in `ToolRegistry.allTools`. Each sets `readOnlyHint` to true, `destructiveHint` to false, and `additionalProperties` to false. Neither call creates an approval ticket.

## desktop_status

The registry description is: Show platform, CPU architecture, OS version, and whether accessibility control is trusted.

The input schema has no properties and an empty required list.

The MCP handler calls `status()` with no arguments. That convenience passes `promptIfNeeded: false`, so this tool does not prompt. The tool result is `ok` true, `command` `status`, and `data` equal to the driver status below. A denied check stays `ok` true. The trust bit is `isGranted` inside `data`.

## corridor status

`corridor status` calls `status(promptIfNeeded: false)`. Standard output is a pretty-printed JSON envelope with sorted keys. `command` is `status`. `data` comes from `CLIStatusData`:

| Field | Value |
| --- | --- |
| `accessibility` | `granted` or `denied` |
| `isTrusted` | the driver's `isGranted` |
| `platform` | the driver's `platform` |
| `osVersion` | the driver's `osVersion` |
| `architecture` | the driver's `architecture` |

Standard error is `[INFO] Accessibility permission: granted` or `[INFO] Accessibility permission: denied`. The process exits `0` when `isGranted` is true and `4` when it is false. Exit `4` is `CLIExitCode.permissionsMissing`.

## desktop_permissions

The registry description is: Check whether accessibility control is trusted. `promptIfNeeded` defaults to false. Set it true to ask macOS to show the system prompt when control is not trusted.

`promptIfNeeded` is an optional boolean. The property description says the same default. The MCP handler reads it only when the argument is a boolean. A missing argument, or a value that is not a boolean, becomes false. The handler then calls `permissions(promptIfNeeded:)`.

The tool result is `ok` true, `command` `permissions`, and `data` equal to the driver status. A denied check stays `ok` true.

`DesktopService.permissions(promptIfNeeded:)` defaults the argument to true, and the no-argument `permissions()` passes true. The MCP tool passes the boolean it parsed, which defaults to false.

## corridor permissions

`corridor permissions` parses `--prompt` with no short flag. Without that flag, `promptIfNeeded` is false. With `--prompt`, it is true. The command calls `permissions(promptIfNeeded:)`.

Standard output is a pretty-printed JSON envelope with sorted keys. `command` is `permissions`. `data` comes from `CLIPermissionsData`:

| Field | Value |
| --- | --- |
| `accessibility` | `granted` or `denied` |
| `isGranted` | the driver's `isGranted` |
| `canPrompt` | the driver's `canPrompt` |
| `guidance` | the driver's `statusDescription` |

This command writes no `[INFO]` line. The exit code is `0` when granted and `4` when not.

## Driver status

`DesktopService.status` and `DesktopService.permissions` both return `driver.checkPermissions(promptIfNeeded:)`. On the macOS driver, the mock driver, and the unverified driver, that function returns a value and does not throw.

`DriverPermissionStatus` encodes these names. `guidance` is omitted when it is nil.

| Field | Meaning |
| --- | --- |
| `state` | `granted`, `denied`, `not_determined`, or `unsupported` |
| `isGranted` | whether control is trusted |
| `canPrompt` | whether a prompt can be offered |
| `platform` | platform name from the driver |
| `osVersion` | OS version string from the driver |
| `architecture` | architecture string from the driver |
| `guidance` | sentence for a person, when set |

`statusDescription` is `guidance` when `guidance` is set. Otherwise it is `Accessibility permission ` followed by the `state` raw value. The drivers below set `guidance`, and they return `state` `granted` or `denied`. The cases `not_determined` and `unsupported` exist on the enum. These drivers do not return them.

### macOS

The executable uses `MacOSAccessibilityDriver` when it is built for macOS and `--mock` is absent.

`checkPermissions` calls `AXIsProcessTrusted`. When `promptIfNeeded` is true and that call is false, it calls `AXIsProcessTrustedWithOptions` with `kAXTrustedCheckOptionPrompt` set to true, and stores that return value as `isGranted`. When control is already trusted, the prompt option is not passed.

`canPrompt` is the opposite of `isGranted`. A denied check reports `canPrompt` true even when this call did not prompt. `platform` is `macos`. `osVersion` is `ProcessInfo.processInfo.operatingSystemVersionString`. `architecture` is the literal `arm64`.

Trusted guidance: `Accessibility control is trusted.`

Untrusted guidance: `Accessibility control is not trusted. Next: turn on the app that starts LaconIQ Corridor in System Settings → Privacy & Security → Accessibility, then retry.`

### Mock

`--mock` selects `MockAccessibilityDriver` in `main.swift`. A new mock starts granted. `platform` is `mock`, `osVersion` is `1.0`, and `architecture` is `arm64`. `canPrompt` is true when `promptIfNeeded` is true and the simulated grant is false.

Granted guidance: `Permission granted.`

Denied guidance: `UNVERIFIED: Permissions unverified or denied. Next: run without --mock on a Mac, then turn on accessibility control if macOS asks.`

### Other builds

A build that is not macOS, run without `--mock`, uses `UnverifiedAccessibilityDriver` with platform name `Unknown`. `isGranted` is false, `canPrompt` is false, `state` is `denied`, `osVersion` is `unknown`, and `architecture` is `unknown`.

Guidance: `UNVERIFIED: Unknown accessibility permissions unverified. Next: run LaconIQ Corridor on a Mac.`

## Doctor

`corridor doctor` calls `status(promptIfNeeded: false)`. The exit code is `0` or `4` from the same trust bit. Standard error is `[INFO] Accessibility trust: granted` or `[INFO] Accessibility trust: denied`.

`command` is `doctor`. `data` is `binaryPath`, `accessibility` (`granted` or `denied`), and `isTrusted`. `binaryPath` is the executable path from `_NSGetExecutablePath`, resolved with `realpath` when that call succeeds.
