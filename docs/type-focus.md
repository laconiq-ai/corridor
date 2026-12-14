# Type and focus

People read **LaconIQ Corridor**.

LaconIQ Corridor writes the accessibility focused attribute on the target element before it posts keystrokes. `corridor type` and `desktop_type` reach that write through `performType` on macOS. The write’s result is left unread. The keystrokes post after it.

## The write, then the keystrokes

On macOS, `MacOSAccessibilityDriver.performType` requires typing to be enabled, checks that the stored locator still matches the live element, and resolves the `@ref`. It then calls `AXActionExecutor.performType`.

When the target application is inactive, that method activates it with `activateAllWindows` and `activateIgnoringOtherApps`, then waits 150 milliseconds. It performs `AXPress` on the element. It sets `kAXFocusedAttribute` to true with `AXUIElementSetAttributeValue`. It waits 50 milliseconds. When `clearExisting` is true, it sets `kAXValueAttribute` to an empty string. It then posts one key-down and one key-up per character to `cghidEventTap`. Each event carries that character as a Unicode string. The wait between characters is `typingIntervalMs`, which `corridor type` and `desktop_type` leave at the default of 15 milliseconds.

The `AXPress` result and the focused-attribute result are both discarded. The method leaves `kAXFocusedAttribute` unread after the write. The post target is the HID event tap.

`corridor focus` and `desktop_focus` use `performFocus` for the same attribute. A successful write there returns outcome `confirmed`, action `focus`, and the message `Element '<refId>' focused successfully.`

## When the focus write fails

An `AXError` other than success from the focused-attribute write stays unused. The 50 millisecond wait runs. The focus error raises nothing inside `performType`.

`clearExisting` defaults to false. `corridor type` and `desktop_type` leave it false unless `--clear` or `clearFirst` is set. With `clearExisting` false, the keystroke loop runs. Delivery follows the system keyboard focus at that moment. The return is outcome `acknowledged`, action `type`, `sideEffectState` `acknowledged`, `isRetryable` false, and `durationMs` 0. The message is `Dispatched typed text to element '<refId>'.` Metadata is empty. The message names the ref and leaves the typed characters out.

With `clearExisting` true, the method next writes an empty `kAXValueAttribute`. A failed clear throws `ACTION_FAILED` with reason `Failed to clear existing text on '<refId>' (AXError: <raw>).` That throw is the clear, and it happens before the keystroke loop. The focus error stays unused on that path too. A clear that succeeds falls through into the same keystroke loop and the same `acknowledged` result.

The same failed focus write inside `performFocus` throws `DriverError.actionExecutionFailed`. The service reports that as `ACTION_FAILED`. The reason is `Failed to set focus attribute on '<refId>' (AXError: <raw>).`

A character whose key event cannot be built is skipped inside the loop. That skip is separate from the focus write. The method returns `acknowledged` when the loop ends.

## Calls that stop before the focus write

Typing off throws `PILOT_KEYBOARD_DISABLED` before the attribute write. A failed live check throws `TARGET_VERIFICATION_FAILED` before the attribute write. On an approved ticket, that failure invalidates the ticket. A ref the macOS driver cannot resolve throws `ELEMENT_NOT_FOUND` before the attribute write.

With approval required, the first `corridor type` or `desktop_type` stores a ticket and returns `approval_required`. The focused attribute stays as it was, and the call posts no keystroke. The approved retry calls `performType`, which is the sequence above. Ticket storage is in [Approval](approval.md).

## Mock

With `--mock`, `MockAccessibilityDriver.performType` sets `isFocused` to true on the matched element and updates that element’s value in memory. Keystroke posting stays on the macOS driver. A missing element throws `ELEMENT_NOT_FOUND` before that assignment. The mock returns outcome `confirmed` and the message `Typed text into element <refId>`. A failed focus write has no separate mock result.

## Other systems

An operating system other than macOS uses `UnverifiedAccessibilityDriver`. `performType` throws `DriverError.unverifiedPlatform` before any focus write and before any keystroke. The driver description starts with `UNVERIFIED:`. The service maps that error to `INTERNAL_ERROR` and keeps the description as the reason. See [What it does not do](limits.md).

## A second type method

`ActionBridge.type` is public. `corridor type` and `desktop_type` call `DesktopService.type`, which calls the driver `performType` above. `ActionBridge.type` sets `kAXFocusedAttribute` to true, discards the result, waits 50 milliseconds, and posts key-down and key-up events on `cghidEventTap`. That method has no `AXPress` and no `clearExisting` clear. A failed focus write returns success with `Typed text into element <refId>.`

See [MCP tools](tools.md) and [Guardrails](guardrails.md).
