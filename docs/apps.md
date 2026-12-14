# Apps and windows

People read **LaconIQ Corridor**.

`corridor list-apps` and `corridor list-windows` print the running applications and the on-screen windows. The MCP tools that call the same service methods are `desktop_list_apps` and `desktop_list_windows`.

Both commands are read-only. They take no command arguments, they leave the session store untouched, and they create no approval ticket. A token after the verb stays unread, and every row the driver returns is printed. `--session` is stored as the launch session. These two methods leave that value unused. `--format` is accepted and discarded. The output stays JSON.

`Sources/laconiq-corridor/main.swift` chooses the driver. `--mock` uses `MockAccessibilityDriver`. A Mac launch uses `MacOSAccessibilityDriver.shared`. A launch that is neither `--mock` nor macOS uses `UnverifiedAccessibilityDriver` with the platform name `Unknown`.

## Output

Success is exit `0`. Standard output is one `CommandEnvelope`. The encoder pretty-prints and sorts keys. `ok` is true, `command` is the verb, and `data` holds the list. `error` is null.

```json
{
  "command": "list-apps",
  "data": {
    "apps": []
  },
  "error": null,
  "ok": true
}
```

`list-windows` uses the same envelope with `command` set to `list-windows` and `data.windows` holding the rows. An empty list is still success.

`--mock` also writes this line to standard error:

`[INFO] Running with MockAccessibilityDriver (--mock engaged).`

A driver error is mapped in `DesktopService` and printed with `printJSONError`. The Mac listers return arrays and do not throw. On a non-Mac launch without `--mock`, both methods throw `DriverError.unverifiedPlatform`. That maps to `INTERNAL_ERROR` and exit `1`. Standard error gets `[ERROR] ServiceError INTERNAL_ERROR`. Standard output is `ok` false, with `code` and `error_code` set to `INTERNAL_ERROR`, `exit_code` and `exitCode` set to `1`, and `message` and `error` set to:

`INTERNAL_ERROR: UNVERIFIED: [Unknown] Unknown accessibility adapter is explicitly UNVERIFIED. Next: run LaconIQ Corridor on a Mac. Next: retry the command. If it keeps failing, quit and start corridor again.`

## list-apps

```sh
corridor list-apps
```

Help text: `List running applications that have a name`.

The command calls `DesktopService.listApplications()`, which calls `driver.listApplications()`, and prints the array under `apps`.

On macOS, `AppResolver.listApplications` reads `NSWorkspace.shared.runningApplications` and drops terminated processes. A row is kept when `localizedName` is non-empty and the pid is greater than 0. Hidden applications stay in the list. Each row is an `AppInfo`:

| Field | JSON key | Meaning |
| --- | --- | --- |
| pid | `pid` | Process id |
| name | `name` | `localizedName` |
| bundle id | `bundleId` | `bundleIdentifier`, or null when the process has none |
| active | `isActive` | The running application's `isActive` flag |
| hidden | `isHidden` | The running application's `isHidden` flag |

Names are ordered with `localizedCaseInsensitiveCompare` ascending.

`desktop_list_apps` is tool 3 in `ToolRegistry.allTools`. Its description is: `List running applications that have a localized name, with PID, bundle ID, the active flag, and the hidden flag.` The schema has no properties, an empty `required` list, and `additionalProperties` false. `readOnlyHint` is true. `destructiveHint` is false. The tool result is `ok` true, `command` `list_apps`, and `data.apps` as the same `AppInfo` array. `MCPServerEngine.canonicalizeToolName` accepts `desktop_list_apps`, `list_apps`, and `list-apps`.

### Mock applications

`MockAccessibilityDriver.listApplications` returns the in-memory apps in insertion order. Each row has `isActive` true and `isHidden` false.

| Name | PID | Bundle id |
| --- | --- | --- |
| MockEditor | 1001 | `com.laconiq.mock.editor` |
| MockTerminal | 1002 | `com.laconiq.mock.terminal` |
| MockSettings | 1003 | `com.laconiq.mock.settings` |

`scripts/smoke.sh` runs `corridor --mock --session smoke list-apps`. It sorts the names and expects `MockEditor`, `MockSettings`, `MockTerminal`, and bundle ids that start with `com.laconiq.mock.`.

`APP_NOT_FOUND` and `AMBIGUOUS_APP_NAME` tell a person to run `corridor list-apps` and pass a listed pid or bundle id. `AppQuery.fromString` treats an integer as a pid, a token that contains `.` and no space as a bundle id, and any other string as a name.

## list-windows

```sh
corridor list-windows
```

Help text: `List on-screen windows with title, PID, and bounds`.

The command calls `DesktopService.listWindows()`, which calls `driver.listWindows()`, and prints the array under `windows`.

On macOS, `AppResolver.listWindows` calls `CGWindowListCopyWindowInfo` with `optionOnScreenOnly` and `excludeDesktopElements`. If that call does not yield a dictionary array, the command prints an empty `windows` array and exits `0`.

A window is kept when all of these hold:

- `kCGWindowLayer` is the integer `0`.
- `kCGWindowOwnerPID`, `kCGWindowOwnerName`, `kCGWindowBounds`, and `kCGWindowNumber` are present in the expected types.
- Width and height are each at least 10. A missing bounds number is read as `0`, so that window is skipped.

Each row is a `WindowInfo`:

| Field | JSON key | Meaning |
| --- | --- | --- |
| id | `id` | `w-` plus `kCGWindowNumber` |
| title | `title` | Window name, then the fallback below |
| app name | `appName` | `kCGWindowOwnerName` |
| pid | `pid` | `kCGWindowOwnerPID` |
| bounds | `bounds` | `x`, `y`, `width`, and `height` as doubles from the bounds dictionary |
| focused | `isFocused` | Stored as false on every macOS row |
| accessible | `isAccessible` | True when copying `kAXRoleAttribute` from the application element succeeds |

The title starts as `kCGWindowName`, or an empty string when that name is missing. When the title is empty and `isAccessible` is true, the lister walks that application's `kAXWindowsAttribute` and takes the first non-empty `kAXTitleAttribute`. When the title is still empty, it becomes the owner name. The rows stay in window-list order.

`desktop_list_windows` is tool 4 in `ToolRegistry.allTools`. Its description is: `List on-screen windows at layer 0 that are at least 10 points wide and tall, with title, owner name, PID, and bounds.` The schema has no properties, an empty `required` list, and `additionalProperties` false. `readOnlyHint` is true. `destructiveHint` is false. The tool result is `ok` true, `command` `list_windows`, and `data.windows` as the same `WindowInfo` array. The canonical name also accepts `list_windows` and `list-windows`.

### Mock windows

`MockAccessibilityDriver.listWindows` walks each mock app's windows. `isAccessible` is true. The ids are the fixture ids.

| Id | App | PID | Title | Bounds | `isFocused` |
| --- | --- | --- | --- | --- | --- |
| `win_1` | MockEditor | 1001 | MockEditor — Untitled.txt | 0, 0, 1024, 768 | true |
| `win-1002-1` | MockTerminal | 1002 | MockTerminal — zsh | 100, 100, 800, 600 | false |
| `win-1003-1` | MockSettings | 1003 | MockSettings — Preferences | 200, 200, 600, 450 | false |

### Window ids in press

`WINDOW_NOT_FOUND` tells a person to run `corridor list-windows` and pass a listed window id.

`corridor press` with a non-empty `--window` / `-w` calls `listWindows()` and keeps the row whose `id` equals that argument and whose `pid` equals the resolved application. A miss is `WINDOW_NOT_FOUND`, exit `3`.

When an approved press ticket carries a window id, the lookup matches `id` only. A throw from `listWindows()`, or no row with that id, leaves the target window unset and the press continues.
