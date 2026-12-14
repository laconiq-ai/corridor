# Key events

People read **LaconIQ Corridor**.

A press posts two keyboard events for the combo key. The key-down is posted first. The key-up is posted second. Command, shift, option, and control are flags on both events.

## Who posts

`corridor press` and `desktop_press` call `DesktopService.press`. On macOS the driver method is `MacOSAccessibilityDriver.performPress`, which calls `AXActionExecutor.performPress`.

The two posts run after the destructive-shortcut check, the frontmost-application check, and the focused-window check when a window was requested. An unrecognized virtual key throws `INVALID_KEY_COMBO` and posts nothing.

## Post order

Both events share one `CGEventSource` in state `hidSystemState`. Both use the virtual key code from `mapKeyToVirtualKeyCode` for the combo key.

`performPress` creates the key-down (`keyDown: true`), then creates the key-up (`keyDown: false`). When either create fails, it throws `actionExecutionFailed` for action `press` and reason `Failed to create CGEvent keyboard events.` and posts nothing. `DesktopService` maps that driver error to `ACTION_FAILED: Action 'press' failed: Failed to create CGEvent keyboard events. Next: read the reason, capture a fresh snapshot if the screen changed, then retry.`

It assigns the modifier flags to the key-down, then assigns that same flag set to the key-up. It posts the key-down on `cghidEventTap`, then posts the key-up on `cghidEventTap`. The two posts run with no wait between them.

The key-up carries the same flags as the key-down. A successful press returns outcome `acknowledged`, action `press`, and `sideEffectState` `acknowledged`. The message is `Dispatched key combination '<combo>' to target application '<name>' (PID <pid>).`

## Modifiers on those events

The flag set starts empty. `performPress` inserts each modifier the combo contains, in this source order:

1. Command inserts `maskCommand`.
2. Shift inserts `maskShift`.
3. Option inserts `maskAlternate`.
4. Control inserts `maskControl`.

The function modifier (`fn`, `function`) is parsed onto the combo and stays off the flag set. `fn+f` posts a key-down of `f`, then a key-up of `f`, both with an empty flag set.

Command, shift, option, control, and function are flag bits on the combo key in this function. This function posts a key-down and a key-up only for the combo key. The order of names in the combo string leaves the post order and the flag insertion order unchanged. `cmd+shift+c` and `shift+cmd+c` both post:

1. Key-down of `c` with the command flag and the shift flag.
2. Key-up of `c` with the command flag and the shift flag.

A combo with an empty modifier set, such as `return`, posts:

1. Key-down of `return` with an empty flag set.
2. Key-up of `return` with an empty flag set.

## The same sequence elsewhere

`ActionBridge.press` inserts command, shift, option, and control in that order, assigns those flags to the key-down and then the key-up, and posts key-down then key-up on `cghidEventTap`. The function modifier stays off those flags. When either event fails to create, it returns a failure, `Failed to create keyboard events.`, and posts nothing. No source file in this tree calls `ActionBridge`.

The mock `performPress` appends a recorded action named `press` whose payload is the combo key. It posts no key-down and no key-up.

On a system other than macOS, the unverified-platform stub throws `unverifiedPlatform` before a key event.

See [Key press](press.md).
