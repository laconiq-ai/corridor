# Press target

People read **LaconIQ Corridor**.

`DesktopService.press` chooses the application, then the window. `corridor press` and the MCP tool `desktop_press` both call it. The app argument is required. `windowId` is optional.

## The app argument

`corridor press <combo>` reads the application from `--app` or `-a`. The parser requires that option before it builds the press command. A missing `--app`, including `--app` as the last token with no value after it, exits `2` with `INVALID_ARGUMENTS` and this message:

`Missing required argument: --app <Name|PID|bundleId> (keyboard targeting requires explicit app bound)`

`--app=` passes an empty string into the service. `DesktopService.press` treats a nil app and an empty app the same way. After the combo is parsed and a destructive shortcut is refused, it throws `MISSING_ARGUMENT` (exit `2`):

`MISSING_ARGUMENT: Missing required argument 'app'. Usage: Keyboard combo press must be bound to a target application: --app <name|pid|bundleId> Next: pass that argument and retry.`

That throw happens before the typing-enabled check and before `resolveApplication`.

`desktop_press` lists `combo` and `app` as required. The handler reads `app` as a string (`combo` may also arrive as `keys`). When either value is missing, the handler throws `MISSING_ARGUMENT` for `combo/app`, with usage `Parameters 'combo' and 'app' are required`. An empty `app` string reaches the service and throws the service `MISSING_ARGUMENT` for `app`.

The helper `press(combo:app:)` calls the full method with `windowId: nil`.

A present app string is trimmed, then classified by `AppQuery.fromString`:

- A string that parses as an `Int32` is a PID.
- A string that contains `.` and contains no space is a bundle id.
- Every other string is a name.

On macOS, `AppResolver.resolve` searches running applications that have not terminated.

- A PID matches the first application with that process id. No match is `APP_NOT_FOUND` (exit `3`).
- A bundle id matches a case-insensitive bundle identifier. No match is `APP_NOT_FOUND`. More than one match is `AMBIGUOUS_APP_NAME` (exit `2`).
- A name matches a case-insensitive `localizedName`. One match is the target. More than one exact match is `AMBIGUOUS_APP_NAME`. Zero exact matches continue to a case-insensitive substring of `localizedName`, with the same one-match rule. An empty name after trimming is `APP_NOT_FOUND`.

The resolved record carries that application's PID, name, bundle id, and process start time. The frontmost application is used only later, as a check that this resolved PID is frontmost. It is never filled in as a default app.

The mock driver matches a PID exactly, then a bundle id with case-sensitive equality, then a case-insensitive exact name, then a case-insensitive substring. More than one match is `AMBIGUOUS_APP_NAME`. No match is `APP_NOT_FOUND`.

`APP_NOT_FOUND` reads: `Application '<query>' was not found or is not running. Next: open the app, or run corridor list-apps and pass a listed PID or bundle id.` The `<query>` text is the name when the query has a name, otherwise the PID digits, otherwise `0`.

`AMBIGUOUS_APP_NAME` names each candidate as `Name (PID: n)` and points the caller at `corridor list-apps` for a PID or bundle id.

The window lookup runs only after this resolution succeeds.

## windowId

The service parameter is `windowId`. The terminal option is `--window` or `-w`. The MCP schema field is `window`, described as an optional target window id. The handler uses `window` when that value is a string, and otherwise uses `windowId` when that value is a string. The schema sets `additionalProperties` to false. The call handler still accepts a `windowId` argument when `window` is absent.

A nil `windowId` and an empty `windowId` leave the window unset. `--window` as the last token, with no value after it, is nil. `--window=` is an empty string. Both skip the lookup.

When the string is non-empty, `DesktopService.press` calls `listWindows()` and keeps the first window whose `id` equals that string and whose `pid` equals the resolved application's PID. Any other result throws `WINDOW_NOT_FOUND` (exit `3`):

`WINDOW_NOT_FOUND: Window '<id>' was not found. Next: run corridor list-windows and pass a listed window id.`

On macOS the listed id is `w-` plus the Core Graphics window number. The list is on-screen windows at layer 0, at least 10 points wide and 10 points tall, with desktop elements excluded. The window title is stored on that record. Selection compares `id` and `pid`.

A window id whose owner PID differs from the resolved application fails that check and is `WINDOW_NOT_FOUND`.

## When the app is omitted

The terminal command stops in the parser. No application is resolved, no window list is read, and no key event is posted.

The MCP handler stops when `app` is not a string. The service stops when `app` is nil or empty, after the destructive-shortcut check and before `resolveApplication`.

## When windowId is omitted

`targetWindow` stays nil. The combo stays bound to the resolved application.

On macOS, `AXActionExecutor.performPress` activates that application when it is not already active, using `activateAllWindows` and `activateIgnoringOtherApps`, then waits 150 milliseconds. The frontmost process id has to equal the resolved PID. The focused-window read runs only when a window record was passed, so an omitted window skips that read and skips the title comparison. The driver then posts a key-down and a key-up on the HID event tap while that application is frontmost.

The mock driver records the combo for the resolved PID and leaves the window argument unused.

When approval is required, the ticket locator stores `windowId` as nil. The ticket arguments and metadata store the key `windowId` as `""`. A later `executeTicket` rebuilds the application from the locator PID, bundle id, and process start time. A nil locator window id leaves `targetWindow` nil, and the press uses the same application-level path.

An empty `windowId` also skips the first lookup. The locator stores that empty string (`targetWin?.id ?? windowId`). On replay the service searches for a window whose id is `""`. A miss leaves `targetWindow` nil, and the press continues on the application.

## When windowId is set

The matched `WindowInfo` is the press window. The ticket locator stores that window's id. The ticket arguments store the caller's string.

On macOS the executor reads the focused window of the target application. A missing focused window fails with `Target window '<id>' verification failed: target application has no focused window.` When the focused window title is read and the stored window title is non-empty, the two titles have to be equal. A difference fails with `Target window title mismatch: expected '<stored title>' but active window is '<focused title>'.` An empty stored title, or a failed title read, skips the title comparison, and the key events still post. The comparison uses those titles. The focused window's Core Graphics number stays out of the check.

On replay, a stored locator window id selects the first listed window with that id. The replay match is on `id` alone. A list failure or a missing id leaves `targetWindow` nil, and the press continues on the application.

See [Approval](approval.md) and [Guardrails](guardrails.md).
