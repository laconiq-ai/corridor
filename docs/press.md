# Key press

People read **LaconIQ Corridor**.

LaconIQ Corridor sends one key combination to one running application. The MCP tool is `desktop_press`. The terminal command is `corridor press <combo> --app <Name>`.

## Combo

A combo is modifiers and one key, joined by `+`. A single key such as `return` or `tab` is valid.

Modifier names:

- Command: `cmd`, `command`, `super`, `win`, `meta`
- Shift: `shift`
- Option: `opt`, `option`, `alt`
- Control: `ctrl`, `control`
- Function: `fn`, `function`

The key token is stored lowercased. `cmd++` is command plus the plus key. An empty string, a leading `+`, a lone trailing `+`, an empty token, or two keys is `INVALID_KEY_COMBO`.

On macOS the posted event accepts `a` through `z`, `0` through `9`, `return` and `enter`, `tab`, `space`, `delete` and `backspace`, `escape` and `esc`, and the arrow keys `up`, `down`, `left`, and `right`. Command, shift, option, and control are copied onto the key-down and the key-up. The function modifier is parsed and stays off those event flags. A key outside that set is `INVALID_KEY_COMBO` when the macOS driver builds the event. An unrecognized key can still receive an approval ticket, because that virtual-key check runs at post time.

## Call

`desktop_press` requires `combo` and `app`. The combo may also arrive as `keys`. `app` is a name, a PID, or a bundle id (a string that contains `.` and no space). Optional `window` or `windowId` is a window id on that app. Optional `approval_ticket` may also arrive as `approvalTicket`.

```json
{"combo": "cmd+c", "app": "Example"}
```

`corridor press` takes the combo as the first argument and requires `--app` (`-a`). Optional `--window` (`-w`) is the window id. Optional `--approval-ticket` (`-t`) replays an approved ticket.

The service checks that the session is not under human takeover, parses the combo, and applies the destructive-shortcut block below. It then requires an app. A missing app is `MISSING_ARGUMENT`.

Typing is on for `corridor mcp`. A terminal `corridor press` leaves keyboard injection off until `LACONIQ_ALLOW_KEYBOARD=1` or one of `--enable-keyboard`, `--allow-physical-keyboard`, or `-k`. That off state is `PILOT_KEYBOARD_DISABLED` and exit `1`. The destructive-shortcut block runs earlier, so a blocked combo on a launch where typing is off still returns `DESTRUCTIVE_SHORTCUT_BLOCKED`.

A press that passes the block, with approval required, stores a ticket and returns `approval_required`. The action is `press`. The synthetic ref is `@press:<pid>`. A person runs `corridor approve <ticketId>`. The retry sends the same combo, app, and window with `approval_ticket`. Replaying a ticket checks the block again before a key event. The MCP server leaves approval to that command.

On macOS the driver brings the target application frontmost, then posts a key-down and a key-up while that process is the frontmost application. When the resolved window has a title, the focused window title has to equal it.

The mock driver records the press in memory after the same destructive check.

## Destructive-shortcut block

`KeyCombo.isDestructive` refuses the combo before a ticket is created. The code is `DESTRUCTIVE_SHORTCUT_BLOCKED`. The process exits `1`.

The message is: `Shortcut '<combo>' stays blocked. Next: choose a shortcut that does not quit, close, or force-quit, then retry.`

A combo is blocked when any rule below matches. A combo that also holds shift, or any other modifier, stays blocked when a rule matches.

- The modifiers include command, and the key is `q` or `w`. This blocks `cmd+q`, `cmd+w`, and `cmd+shift+q`.
- The modifiers include command and option, and the key is `esc` or `escape`. This blocks `cmd+opt+esc` and `cmd+option+escape`.
- The modifiers include control and command, and the key is `q`. This blocks `ctrl+cmd+q`.
- The modifiers include control and option, and the key is `delete` or `backspace`. This blocks `ctrl+opt+delete` and `ctrl+option+backspace`.

The terminal command applies that check after it parses the combo and before it creates or consumes a ticket. `DesktopService.press` throws the same error after parse, and before the app check, the typing check, and ticket creation. Consuming a press ticket runs the check again. The macOS driver runs it once more, through `isDestructive` and `isBlockedShortcut`, before it posts a key-down and a key-up. The mock driver throws on `isDestructive` and records nothing.

`corridor mcp` turns typing on. The destructive-shortcut block stays in force on that launch.

See [Guardrails](guardrails.md), [MCP tools](tools.md), and [Approval](approval.md).
