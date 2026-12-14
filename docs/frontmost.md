# Frontmost application

People read **LaconIQ Corridor**.

On a Mac, LaconIQ Corridor records the frontmost application as the running process whose active flag is true. `corridor list-apps` returns that process inside `data.apps`, with `isActive` set to true.

## How the Mac driver chooses it

A Mac launch without `--mock` uses `MacOSAccessibilityDriver.shared`. `MacOSAccessibilityDriver.listApplications` calls `AppResolver.listApplications`.

`AppResolver.listApplications` reads `NSWorkspace.shared.runningApplications`. A process stays in the list when it is still running, `localizedName` is a non-empty string, and `processIdentifier` is greater than 0. Each kept process becomes an `AppInfo`:

| Field | JSON key | Source on that process |
| --- | --- | --- |
| pid | `pid` | `processIdentifier` |
| name | `name` | `localizedName` |
| bundle id | `bundleId` | `bundleIdentifier`, or null when the process has none |
| active | `isActive` | `isActive` |
| hidden | `isHidden` | `isHidden` |

`isActive` is the frontmost mark. The method copies the Boolean macOS reports for that process. It copies `isHidden` the same way, so the two flags stay independent: a process macOS reports as both active and hidden is returned with both values true. The array is then sorted by `name` with `localizedCaseInsensitiveCompare`, ascending. Name order decides where the frontmost row sits. The row to read is the one whose `isActive` is true.

## What list-apps returns for it

```sh
corridor list-apps
```

Help text: `List running applications that have a name`.

The command calls `DesktopService.listApplications()`, which calls `driver.listApplications()`, and prints one `CommandEnvelope`. The encoder pretty-prints and sorts keys. Success is exit `0`. `ok` is true, `command` is `list-apps`, and `error` is null. `data.apps` is the full array.

The frontmost application is the object in that array with `isActive` true:

```json
{
  "command": "list-apps",
  "data": {
    "apps": [
      {
        "bundleId": "com.example.Calendar",
        "isActive": false,
        "isHidden": false,
        "name": "Calendar",
        "pid": 2104
      },
      {
        "bundleId": "com.example.Notes",
        "isActive": true,
        "isHidden": false,
        "name": "Notes",
        "pid": 4412
      }
    ]
  },
  "error": null,
  "ok": true
}
```

The names, pids, bundle ids, and hidden flags above are the live process values, shown here so the shape is visible. Notes is the frontmost application because `isActive` is true. Calendar is earlier in the array because `Calendar` sorts before `Notes`. When every kept process reports `isActive` false, the command still prints the array and leaves every `isActive` false.

`desktop_list_apps` calls the same service method. The tool result is `ok` true, `command` `list_apps`, and `data.apps` as the same `AppInfo` array. Its description is: `List running applications that have a localized name, with PID, bundle ID, the active flag, and the hidden flag.`

## Where a key combo reads it again

`corridor list-apps` copies each process's `isActive`. `AXActionExecutor.performPress` reads `NSWorkspace.shared.frontmostApplication` before it posts a key combo.

When `NSRunningApplication(processIdentifier: targetApp.pid)` exists and that object's `isActive` is false, the executor calls `activate(options: [.activateAllWindows, .activateIgnoringOtherApps])` and waits 150 milliseconds. It then requires a frontmost application:

- A missing `frontmostApplication` fails with `No frontmost application detected on system.`
- A `processIdentifier` other than `targetApp.pid` fails with `Target application '<name>' (PID <pid>) is not the frontmost active application (active application is '<localizedName>' PID <frontmost pid>).` The localized name in that sentence is empty when the frontmost application has none.
- `frontmost.isActive` false fails with `Target application '<name>' (PID <pid>) is not active.`

`DesktopService` maps each of those failures to `TARGET_VERIFICATION_FAILED`. The message is `TARGET_VERIFICATION_FAILED: Live UI element failed verification (status: target_verification_failed): <reason> Next: capture a fresh snapshot, then retry the action.`

`performType` uses the same activate-and-wait when the target process exists and `isActive` is false, then posts keystrokes. The `frontmostApplication` read in this section is the press check.

See [Guardrails](guardrails.md).
