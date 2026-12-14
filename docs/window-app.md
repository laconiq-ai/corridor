# How list-windows handles an app

LaconIQ Corridor returns every window the active driver keeps when you run `corridor list-windows`. The `listWindows` command case carries no application name, PID, or bundle id. Omitting an app argument is the call this command implements. An app token written after the verb is left unread, and the printed rows are that same full list.

## Parsing

`CLIRunner.parseCommand` matches the verb `list-windows` and returns `.listWindows`. That case returns before it reads the remaining tokens. It does not call `extractOption` for `--app` or `-a`, and it does not call `extractPositional`.

`CLIRunner.execute` copies tokens that are not global options into the command token list. The global scan removes `--mock`, `--mcp`, `--enable-keyboard`, `--allow-physical-keyboard`, `-k`, `--format`, `-f`, `--session`, `-s`, and the `=` forms of `--format`, `-f`, `--session`, and `-s`. `--app` and `-a` stay in the token list, reach `parseCommand`, and drop when `.listWindows` is returned.

Help text for the command is `List on-screen windows with title, PID, and bounds`.

## When the app argument is omitted

`corridor list-windows` dispatches `.listWindows`. The handler calls `service.listWindows()` and prints the array under `windows`, with `command` set to `list-windows`. A successful call exits `0`.

`DesktopService.listWindows()` returns `driver.listWindows()`. The method takes no app string. A `DriverError` from the driver is rethrown as a `ServiceError`.

On a Mac, without `--mock`, `main.swift` selects `MacOSAccessibilityDriver.shared`. Its `listWindows()` calls `AppResolver.listWindows()`.

`AppResolver.listWindows()` takes no app. It reads `CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)`. `.optionOnScreenOnly` keeps windows that are on screen. `.excludeDesktopElements` leaves desktop elements out of the list Quartz returns. `kCGNullWindowID` asks for every window in that list. When the copy is not an array of dictionaries, the function returns an empty array, and the command prints that empty `windows` array.

A dictionary stays when every one of these fields is present:

- `kCGWindowLayer` is an `Int` equal to `0`
- `kCGWindowOwnerPID` is an `Int32`
- `kCGWindowOwnerName` is a `String`
- `kCGWindowBounds` is a dictionary
- `kCGWindowNumber` is an `Int`

The owner name and the owner PID are the app fields on the Quartz record. A window whose owner name is missing, or is not a string, is skipped. A window whose owner PID is missing, or is not an `Int32`, is skipped. Any owner string that casts to `String` stays, including an empty string. This check uses only the Quartz dictionary.

Width and height must each be at least 10 points. The skip is `rect.width < 10 || rect.height < 10`. A missing bounds number is read as `0`, so that window is skipped. A window that is exactly 10 points wide and 10 points tall stays.

Each kept row stores the owner on `WindowInfo`:

- `appName` is `kCGWindowOwnerName`
- `pid` is `kCGWindowOwnerPID`

The title starts as `kCGWindowName`, or an empty string when that name is missing. When the title is empty and the application element exposes `kAXRoleAttribute`, the lister walks that application's `kAXWindowsAttribute` and takes the first non-empty `kAXTitleAttribute`. When the title is still empty, it becomes the owner name. Those steps label the row. The list still contains every owner that passed the checks, in the order Quartz returned.

`--mock` selects `MockAccessibilityDriver` in `main.swift`. `listWindows()` walks every in-memory app and appends every window stored on that app. `appName` is that app's name, and `pid` is that app's pid.

On a build other than macOS, `UnverifiedAccessibilityDriver.listWindows()` throws `DriverError.unverifiedPlatform`. That path builds no window list and reads no app argument.

## When an app token follows the command

These lines parse as `.listWindows` and call the same `service.listWindows()`:

```sh
corridor list-windows --app TextEdit
corridor list-windows --app=TextEdit
corridor list-windows -a TextEdit
corridor list-windows -a=TextEdit
corridor list-windows TextEdit
corridor list-windows --app
```

A bare `--app` or `-a` is unread as well. Commands that require an app, such as `snapshot`, call `extractOption` and can throw `Missing required argument: --app <Name|PID|bundleId>`. `list-windows` has already returned `.listWindows` by then, so the full driver list is what prints.

## When the app flag is the first token

The first token that survives the global scan is the verb. `corridor --app TextEdit list-windows` parses `--app` as the command. `corridor -a TextEdit list-windows` parses `-a` as the command. `parseCommand` throws `CLIError.unknownCommand`. `execute` logs the error, prints JSON with code `INVALID_ARGUMENTS`, and returns exit code `2`. The message is `Unknown command: '--app'. Run with --help for usage.` or `Unknown command: '-a'. Run with --help for usage.` The driver is not asked for windows.

## MCP

`desktop_list_windows` is tool 4 in `ToolRegistry.allTools`. Its description is `List on-screen windows at layer 0 that are at least 10 points wide and tall, with title, owner name, PID, and bounds.` The input schema has an empty `properties` map, an empty `required` list, and `additionalProperties` set to false. `readOnlyHint` is true. `destructiveHint` is false.

`handleToolsCall` reads `arguments` and uses an empty dictionary when the object is missing. `canonicalizeToolName` turns `list-windows` and `list_windows` into `desktop_list_windows`. `dispatchToolExecution` for that name calls `service.listWindows()` and returns `ok` true, `command` `list_windows`, and `data.windows` as that array. The arguments dictionary stays unread. A call with an `app` key and a call that omits `arguments` both enter `service.listWindows()`.
