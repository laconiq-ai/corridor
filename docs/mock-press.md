# Mock press

People read **LaconIQ Corridor**.

LaconIQ Corridor runs `press` on `MockAccessibilityDriver` when the launch includes `--mock`. `performPress` checks the combo and the process id, appends one recorded action, and returns outcome `confirmed`. The mock applications, windows, and elements keep the values they already had.

## Where it runs

`Sources/laconiq-corridor/main.swift` treats an argument equal to `--mock` as this launch's driver and constructs `MockAccessibilityDriver()`. `corridor press` goes to `CLIRunner` with that object as `driverOverride`, so the runner keeps it. `corridor mcp` and `corridor --mcp` pass the same object into `DesktopService` and `MCPServerEngine`. Both launches set `requireApprovalForMutations` to true. The MCP launch sets `allowPhysicalKeyboard` to true.

The in-memory method is `MockAccessibilityDriver.performPress` in `Sources/LaconiqMock/MockAccessibilityDriver.swift`.

## Checks before that method

These checks leave `recordedActions` and the mock tree as they were.

`corridor press` parses the combo with `KeyCombo.parse`. When `isDestructive` is true, the runner prints `DESTRUCTIVE_SHORTCUT_BLOCKED` and exits `1`. The message is `Shortcut '<combo>' stays blocked. Next: choose a shortcut that does not quit, close, or force-quit, then retry.` `<combo>` is the combo argument. `DesktopService` is not called.

`desktop_press` requires a string `combo` (or `keys`) and a string `app`. A missing pair throws `MISSING_ARGUMENT` for `combo/app`, with usage `Parameters 'combo' and 'app' are required`.

`DesktopService.press` then runs, in order:

1. `assertSessionNotUnderTakeover` on the active session. `corridor press` and `desktop_press` pass a nil session, so the session is `default` unless `--session` set `defaultSessionId`. Takeover throws `HUMAN_TAKEOVER_ACTIVE`, exit `1`.
2. `parseKeyComboSafe`, which calls `KeyCombo.parse`. A bad combo is `INVALID_KEY_COMBO`, exit `2`.
3. `isDestructive` again. The code is `DESTRUCTIVE_SHORTCUT_BLOCKED`, exit `1`. The combo in this message is the service argument.
4. A non-empty `app`. An empty string is `MISSING_ARGUMENT`, exit `2`. The usage is `Keyboard combo press must be bound to a target application: --app <name|pid|bundleId>`.
5. `allowPhysicalKeyboard`. Off throws `PILOT_KEYBOARD_DISABLED` for action `press`, exit `1`, reason `This launch does not have typing enabled.` A terminal press turns typing on with `LACONIQ_ALLOW_KEYBOARD=1`, `--enable-keyboard`, `--allow-physical-keyboard`, or `-k`.
6. `resolveApplication`. The mock matcher reads `apps`. A PID matches that pid. A bundle id matches `bundleId` with case-sensitive equality. A name matches a case-insensitive exact name, then a case-insensitive substring. More than one match is `AMBIGUOUS_APP_NAME`, exit `2`. No match is `APP_NOT_FOUND`, exit `3`.
7. A non-empty `windowId` calls `listWindows()` and keeps the first window whose `id` equals that string and whose `pid` equals the resolved app. A miss is `WINDOW_NOT_FOUND`, exit `3`. An omitted or empty window skips this lookup. `listWindows` reads every mock window and writes nothing.
8. Approval. This launch stores a ticket with action `press` and ref `@press:<pid>`, and returns `approval_required`. The terminal exits `5`. `performPress` stays uncalled.

A fresh mock world holds three apps.

| pid | name | bundle id |
| --- | --- | --- |
| 1001 | MockEditor | `com.laconiq.mock.editor` |
| 1002 | MockTerminal | `com.laconiq.mock.terminal` |
| 1003 | MockSettings | `com.laconiq.mock.settings` |

The windows are `win_1` (focused), `win-1002-1`, and `win-1003-1`.

## Approved retry

`executeTicket` for action `press` skips `verifyElement`. It consumes the ticket, then requires typing, parses metadata `combo`, and refuses a destructive combo. Typing that is off, and a destructive combo, throw after consume and before `performPress`. The mock world stays as it was. The ticket is already consumed.

`corridor press` refuses a destructive combo before `executeTicket`, so that terminal retry leaves the ticket unconsumed.

The replay builds `ResolvedApp` with the locator pid, name `""`, the locator bundle id, and the locator process start time. A stored window id, including `""`, selects the first listed window with that id. A list failure or a missing id leaves `targetWindow` nil, and the call continues.

## What `performPress` checks

The signature is `performPress(combo:targetApp:targetWindow:)`.

`combo.isDestructive` throws `DriverError.destructiveShortcutBlocked` with `combo.rawString`, before `NSLock`. `recordedActions` gains no entry. `DesktopService` maps that driver error to `DESTRUCTIVE_SHORTCUT_BLOCKED`, exit `1`. `KeyCombo.parse` sets `rawString` to the trimmed argument. `corridor press` and `DesktopService.press` already apply this block, so a blocked combo on those calls stops earlier.

A combo is destructive when any rule below matches. Extra modifiers stay in the match.

- The modifiers include command, and the key is `q` or `w`.
- The modifiers include command and option, and the key is `esc` or `escape`.
- The modifiers include control and command, and the key is `q`.
- The modifiers include control and option, and the key is `delete` or `backspace`.

The method then locks and requires `apps` to contain a `MockApp` whose `pid` equals `targetApp.pid`. The comparison uses the pid. A miss throws `DriverError.applicationNotFound` with `AppQuery(pid: targetApp.pid)`. The mapped code is `APP_NOT_FOUND`, exit `3`. The query text is the pid digits, because the query carries a pid and a nil name. The message is `APP_NOT_FOUND: Application '<pid>' was not found or is not running. Next: open the app, or run corridor list-apps and pass a listed PID or bundle id.`

The terminal error object writes `code` as `NOT_FOUND` and `error_code` as `APP_NOT_FOUND`. `desktop_press` writes `error_code` as `APP_NOT_FOUND`.

A press that `resolveApplication` just resolved uses pid `1001`, `1002`, or `1003`, and this check passes. `simulateProcessExit` and `removeApp` drop a pid. A ticket whose locator pid is absent fails the check. On that throw the `apps` array stays as it was.

`targetWindow` is unread. The driver's `allowPhysicalKeyboard` flag is unread. There is no virtual-key table. `KeyCombo.parse` has already lowercased the key. `cmd+c` and `CMD+C` both carry key `c`. `rawString` stays the trimmed argument, so `CMD+C` stays `CMD+C`.

## What changes in the mock world

The passing call appends one `RecordedAction`.

| field | value |
| --- | --- |
| `action` | `press` |
| `refId` | nil |
| `payload` | `combo.key` |

`combo.key` is the lowercased key token. `cmd+c` stores `c`. The modifiers stay off the payload. The pid stays off the record.

`MockApp`, `MockWindow`, and `MockElementNode` keep their names, titles, values, focus, bounds, children, and actions. `activeLocators`, `activeSnapshotIndex`, and the permission flags stay. `win_1` stays focused. `win-1002-1` and `win-1003-1` stay unfocused. The method posts no key event.

A failed check appends nothing.

## What it returns

```swift
ActionExecutionResult(
    outcome: .confirmed,
    action: "press",
    targetRefId: nil,
    message: "Pressed combo: \(combo.rawString)"
)
```

The initializer defaults are `isRetryable` false, `sideEffectState` `confirmed`, `durationMs` `0`, and `metadata` empty. Encoding omits nil `targetRefId`.

`executeTicket` returns that value. `corridor press` with an approved ticket prints one pretty, sorted envelope and exits `0`. For `cmd+c` the document is:

```json
{
  "command" : "press",
  "data" : {
    "action" : "press",
    "durationMs" : 0,
    "isRetryable" : false,
    "message" : "Pressed combo: cmd+c",
    "metadata" : {

    },
    "outcome" : "confirmed",
    "sideEffectState" : "confirmed"
  },
  "ok" : true
}
```

`desktop_press` puts the same fields in the tool text: `ok` true, `command` `press`, and `data` equal to that result. The text is compact JSON with sorted keys. For `CMD+C` the message is `Pressed combo: CMD+C`.

See [Key press](press.md), [--mock](mock.md), [Press target](press-target.md), and [Envelope](envelope.md).
