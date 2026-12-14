# How list-apps identifies an app

People read **LaconIQ Corridor**.

`corridor list-apps` prints every running application the driver keeps. `desktop_list_apps` returns that same list. Both call `DesktopService.listApplications()`, which calls `driver.listApplications()`.

`Sources/laconiq-corridor/main.swift` chooses the driver. `--mock` uses `MockAccessibilityDriver`. A Mac launch uses `MacOSAccessibilityDriver.shared`. Any other launch uses `UnverifiedAccessibilityDriver` with the platform name `Unknown`.

The command takes no application argument. A token after `list-apps` stays unread. `--session` is stored as the launch session and is left unused by this list. `--format` is accepted and discarded. The output stays JSON. The call is read-only: it writes no session record and it creates no approval ticket.

## What counts as an app on a Mac

`MacOSAccessibilityDriver.listApplications` calls `AppResolver.listApplications`. The method comment calls the result running graphical applications sorted by name.

The method reads `NSWorkspace.shared.runningApplications` and drops any process whose `isTerminated` flag is true. A remaining process becomes an `AppInfo` row when both of these hold:

- `localizedName` is present and not an empty string.
- `processIdentifier` is greater than 0.

The name is copied as `localizedName`, including any surrounding spaces. A missing bundle identifier still leaves the row in the list. A hidden application stays in the list. `isActive` is copied onto the row.

Each kept row is an `AppInfo`:

| Field | JSON key | Source |
| --- | --- | --- |
| pid | `pid` | `processIdentifier`, a JSON number |
| name | `name` | `localizedName` |
| bundle id | `bundleId` | `bundleIdentifier` |
| active | `isActive` | the running application's `isActive` flag |
| hidden | `isHidden` | the running application's `isHidden` flag |

`AppInfo` uses synthesized `Codable`. `bundleId` is written only when `bundleIdentifier` is present. `isActive` and `isHidden` are JSON booleans.

The Mac list is ordered by `name` with `localizedCaseInsensitiveCompare` ascending.

Help text for the command: `List running applications that have a name`.

## Fields in the command output

Success exits `0`. Standard output is one `CommandEnvelope`. The encoder pretty-prints and sorts keys. `ok` is true, `command` is `list-apps`, `data.apps` holds the rows, and `error` is null.

```json
{
  "command": "list-apps",
  "data": {
    "apps": [
      {
        "bundleId": "com.laconiq.mock.editor",
        "isActive": true,
        "isHidden": false,
        "name": "MockEditor",
        "pid": 1001
      }
    ]
  },
  "error": null,
  "ok": true
}
```

That object is the first in-memory app. The key order is the CLI sorted-key order.

## MCP

`desktop_list_apps` is tool 3 in `ToolRegistry.allTools`. Its description is: `List running applications that have a localized name, with PID, bundle ID, the active flag, and the hidden flag.` The schema has no properties, an empty `required` list, and `additionalProperties` false. `readOnlyHint` is true. `destructiveHint` is false.

`MCPServerEngine.canonicalizeToolName` accepts `desktop_list_apps`, `list_apps`, and `list-apps`. The tool text is `ok` true, `command` `list_apps`, and `data.apps` as the same `AppInfo` array. `encodeToolResult` serializes that payload with sorted keys, so each app object uses the same key order as the command: `bundleId` when present, then `isActive`, `isHidden`, `name`, and `pid`.

## In-memory apps

`MockAccessibilityDriver.listApplications` returns the in-memory apps in insertion order. Each of the three default apps uses `isActive` true and `isHidden` false.

| Name | PID | Bundle id |
| --- | --- | --- |
| MockEditor | 1001 | `com.laconiq.mock.editor` |
| MockTerminal | 1002 | `com.laconiq.mock.terminal` |
| MockSettings | 1003 | `com.laconiq.mock.settings` |

`scripts/smoke.sh` runs `corridor --mock --session smoke list-apps`. It sorts the names and expects `MockEditor`, `MockSettings`, and `MockTerminal`. It expects every `bundleId` to start with `com.laconiq.mock.`.

## When the driver cannot list

`UnverifiedAccessibilityDriver.listApplications` throws `DriverError.unverifiedPlatform`. `DesktopService` maps that to `ServiceError.internalError`. The command prints `INTERNAL_ERROR` and exits `1`. On a launch that is neither `--mock` nor macOS, the message is:

`INTERNAL_ERROR: UNVERIFIED: [Unknown] Unknown accessibility adapter is explicitly UNVERIFIED. Next: run LaconIQ Corridor on a Mac.`
