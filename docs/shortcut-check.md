# Destructive shortcut check

People read **LaconIQ Corridor**.

LaconIQ Corridor reads `KeyCombo.isDestructive` on a press combo. The service error is `ServiceError.destructiveShortcutBlocked`. The code is `DESTRUCTIVE_SHORTCUT_BLOCKED` and the exit is `1`. The description is `Shortcut '<combo>' stays blocked. Next: choose a shortcut that does not quit, close, or force-quit, then retry.` The combos are listed in [Destructive shortcuts](shortcuts.md). The typing flag is `allowPhysicalKeyboard`, described in [Typing flag](typing-flag.md).

## First press

`desktop_press` with no `approval_ticket` calls `DesktopService.press`. `corridor press` with no `--approval-ticket` reaches that function after the runner check in the next section.

`press` in `Sources/LaconiqCore/Service/DesktopService.swift` runs in this order:

1. `assertSessionNotUnderTakeover`.
2. `parseKeyComboSafe`.
3. `keyCombo.isDestructive`. A true value throws `destructiveShortcutBlocked`.
4. A missing `app` throws `MISSING_ARGUMENT`.
5. `configuration.allowPhysicalKeyboard`. A false value throws `pilotKeyboardDisabled` with action `press` and reason `This launch does not have typing enabled.`
6. `resolveApplication`, then a window id when one was passed.
7. When `requireApprovalForMutations` is true, `createApprovalTicket` with action `press`, then `.approvalRequired`.

`createApprovalTicket` is step 7. Step 3 returns before that call when the combo is destructive. The typing flag is step 5, after the shortcut check.

`corridor mcp` in `Sources/laconiq-corridor/main.swift` sets `allowPhysicalKeyboard` to `true` and `requireApprovalForMutations` to `true`. The comment above that assignment says typing is on, approval stays required, and destructive shortcuts stay blocked inside the service, independent of this flag. On that launch, `press` still runs step 3 before it reads the flag and before `createApprovalTicket`.

## Runner

`CLIRunner` handles `press` in `Sources/LaconiqCore/CLI/CLIRunner.swift`. It parses the combo with `KeyCombo.parse`. When `isDestructive` is true it prints code `DESTRUCTIVE_SHORTCUT_BLOCKED` and returns exit `1`. That return sits before `service.press` and before `executeTicket`. The runner reads `isDestructive` and leaves `allowPhysicalKeyboard` for the service.

## Replay

`desktop_press` with `approval_ticket` calls `executeTicket`. `corridor press` with `--approval-ticket` calls `executeTicket` after the runner check above has passed.

`executeTicket` consumes the ticket, checks the target digest and the arguments digest, and skips live target verification when the action is `press`. The `press` arm then runs in this order:

1. `allowPhysicalKeyboard`. A false value throws `pilotKeyboardDisabled` with action `press` and reason `This launch does not have typing enabled.`
2. `metadata["combo"]` through `parseKeyComboSafe`.
3. `keyCombo.isDestructive`. A true value throws `destructiveShortcutBlocked`.
4. `driver.performPress`.

On this arm the typing flag is step 1 and the shortcut check is step 3. `createApprovalTicket` is the call in `press`, at step 7 of the first-press list. The ticket on this arm was stored by that earlier call.

## Driver

`performPress` runs when `press` finds `requireApprovalForMutations` false, and when the replay arm reaches step 4.

`MacOSAccessibilityDriver.performPress` forwards to `AXActionExecutor.performPress`. The executor reads `allowPhysicalKeyboard` first. It then throws `DriverError.destructiveShortcutBlocked` when `combo.isDestructive` or `isBlockedShortcut(combo)` is true. `isBlockedShortcut` returns true when `isDestructive` is true, then applies those same modifier rules. The key-down and the key-up come after that filter.

On a system other than macOS, `UnverifiedAccessibilityDriver.performPress` throws `DriverError.unverifiedPlatform` before any shortcut check.

`MockAccessibilityDriver.performPress` throws on `isDestructive`, then records the press. `allowPhysicalKeyboard` is absent from that function.

See [Key press](press.md) and [Guardrails](guardrails.md).
