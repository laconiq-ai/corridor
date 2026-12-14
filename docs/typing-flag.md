# Typing flag

People read **LaconIQ Corridor**.

The typing flag is `allowPhysicalKeyboard` on `DesktopServiceConfiguration`. A false value disables physical keyboard injection. The configuration default, the `agentPilot` preset, and the initializer all use `false`.

## Default when MCP starts

`corridor mcp` and `corridor --mcp` start in `Sources/laconiq-corridor/main.swift`. That launch sets the flag to `true` and sets `requireApprovalForMutations` to `true`. Destructive shortcuts stay blocked inside the service on this launch. The comment above the assignment says typing is on, approval stays required, and the destructive list is independent of the flag.

`main.swift` assigns `true` for every MCP start. `LACONIQ_ALLOW_KEYBOARD`, `--enable-keyboard`, `--allow-physical-keyboard`, and `-k` are left unread on this path.

`DesktopService` copies the flag onto the driver during init, and again whenever the configuration changes. On macOS the driver property is `AXActionExecutor.allowPhysicalKeyboard`. The executor initializer defaults to `false`. The MCP service sets it to `true` before `MCPServerEngine.run()`.

The `initialize` instructions include the sentence "Typing is enabled." Help text for the `mcp` command and the `--mcp` option says typing is on for that launch.

With the flag true and approval required, `desktop_type` and `desktop_press` ask for a human approval ticket before any keystroke. Click, set-value, and focus ask for a ticket on this launch too.

`CLIRunner` is the operator path. There the flag starts false. It becomes true when `LACONIQ_ALLOW_KEYBOARD` is the string `1`, or when the arguments include `--enable-keyboard`, `--allow-physical-keyboard`, or `-k`. If the runner itself sees `mcp` or `--mcp`, it sets the flag to true, logs `Launching MCP stdio server mode. Typing is on.`, and returns exit `0`. The engine stays on the launch in `main.swift`.

## When typing is off

The flag is `false`. `type` and `press` throw before they post a keystroke, and before they create an approval ticket.

`DesktopService.type` checks takeover, then resolves the element reference. A missing reference throws first. Otherwise it throws `ServiceError.pilotKeyboardDisabled` with action `type` and reason `This launch does not have typing enabled.`

`DesktopService.press` parses the combo first. A destructive combo throws `DESTRUCTIVE_SHORTCUT_BLOCKED`. A missing app throws `MISSING_ARGUMENT`. Any other combo then throws `pilotKeyboardDisabled` with action `press` and the same reason. The blocked shortcuts are listed in [Guardrails](guardrails.md).

Replaying an approved `type` or `press` ticket checks the flag again inside `executeTicket`. A false flag throws the same error and skips the keystroke path. For `type`, live target verification runs before that check.

The error code is `PILOT_KEYBOARD_DISABLED`. `ServiceError.exitCode` for it is `1`. The description is:

`PILOT_KEYBOARD_DISABLED: Keyboard input for '<action>' is off on this launch. This launch does not have typing enabled. Next: start corridor mcp, where typing is on, or pass --enable-keyboard. set-value writes the accessibility value without keystrokes.`

An operator command prints that description and exits `1`. An MCP `tools/call` returns `isError: true` with `ok: false`, `error.code` `PILOT_KEYBOARD_DISABLED`, and that description as the message.

On macOS, `MacOSAccessibilityDriver.performType`, `AXActionExecutor.performType`, and `AXActionExecutor.performPress` throw `DriverError.pilotKeyboardDisabled` with the same reason before a keyboard event is posted. `ServiceError.from(driverError:)` maps that driver error to `pilotKeyboardDisabled`.

`click`, `set-value`, and `focus` leave this flag unread. `set-value` writes the accessibility value. Those three actions still follow `requireApprovalForMutations` for the launch.
