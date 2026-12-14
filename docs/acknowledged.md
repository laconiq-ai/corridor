# Acknowledged

People read **LaconIQ Corridor**.

LaconIQ Corridor returns status `acknowledged` from two macOS actions, `type` and `press`. `ActionOutcomeStatus.acknowledged` is commented `Dispatched, completion cannot be proven`. A keystroke that reaches this status has been posted, and the executor leaves the element's accessibility value unread afterward. An attribute write that the executor checks returns `confirmed` when `AXUIElementSetAttributeValue` succeeds.

## The status value

`ActionOutcomeStatus` lives in `Sources/LaconiqCore/Driver/DriverTypes.swift`. Its cases are `confirmed` (`OS confirmed action success`), `acknowledged`, `attempted` (`Dispatched, state unknown`), `noEffect` (`Dispatched without observable change`), and `failed` (`Explicit failure`). The action executors construct `confirmed` and `acknowledged`. The other three cases have no return site.

`ActionExecutionResult` stores the case in `outcome`. The `status` property returns `outcome`. JSON encoding writes stored properties, so the result field is `outcome`. The computed `status` property stays out of the JSON. `sideEffectState` is a separate string.

Both acknowledged returns set `sideEffectState` to `acknowledged` and `isRetryable` to false. They leave `durationMs` at the default `0` and `metadata` empty. The `usleep` waits in those methods stay out of `durationMs`.

The only constructors of `.acknowledged` are `AXActionExecutor.performType` and `AXActionExecutor.performPress` in `Sources/LaconiqMacOS/AXActionExecutor.swift`. `DesktopService.type`, `DesktopService.press`, and the `type` and `press` arms of `executeTicket` return that result unchanged as `.executed`.

`corridor type` and `corridor press` print it as `data` in an envelope with `ok` true and exit `0`. `desktop_type` and `desktop_press` return `ok` true, `command` `type` or `press`, and the same object as `data`.

A call that still needs a person returns `status` `approval_required` and stops before either executor runs. That string is the approval pause.

## Type

`type` is `corridor type` and `desktop_type`. On macOS, `MacOSAccessibilityDriver.performType` requires typing, re-checks the live element, resolves the `@ref`, and calls `AXActionExecutor.performType`.

When the target application is inactive, the executor activates it with `activateAllWindows` and `activateIgnoringOtherApps`, then waits 150 milliseconds. It performs `AXPress`. It sets `kAXFocusedAttribute` to true. It waits 50 milliseconds. It then posts one key-down and one key-up per character to `cghidEventTap`. Each event uses virtual key `0` and carries that character as a Unicode string. The wait between characters is `typingIntervalMs`, which these calls leave at 15 milliseconds. `pressReturnAfter` is unread, so the loop adds no return key from that flag.

The return after the loop is outcome `acknowledged`, action `type`, `targetRefId` set to the ref, and the message `Dispatched typed text to element '<refId>'.` The message names the ref and leaves the typed characters out. The executor leaves `kAXValueAttribute` unread after the posts. `acknowledged` records that dispatch.

A character whose key-down or key-up cannot be built is skipped. The loop still returns `acknowledged`. An empty string posts no events and returns the same status.

The `AXPress` result and the focused-attribute result are discarded. A failed focus write still reaches the keystroke loop, and the return can still be `acknowledged`. `performFocus`, used by `corridor focus` and `desktop_focus`, checks the same attribute. Success there returns `confirmed` and the message `Element '<refId>' focused successfully.` Failure there throws `ACTION_FAILED` with reason `Failed to set focus attribute on '<refId>' (AXError: <raw>).`

### The clear write

When `clearExisting` is true, `performType` writes `kAXValueAttribute` to an empty string before the keystroke loop. `corridor type` and `desktop_type` leave `clearExisting` false unless `--clear` or `clearFirst` is set.

A failed clear throws `ACTION_FAILED` with reason `Failed to clear existing text on '<refId>' (AXError: <raw>).` That throw happens before the keystroke loop.

A clear that succeeds continues into the keystroke loop. The method's return is `acknowledged`. That status is the keystroke dispatch. The empty-string write has already succeeded, and the result's `outcome` is `acknowledged`.

```json
{
  "action": "type",
  "durationMs": 0,
  "isRetryable": false,
  "message": "Dispatched typed text to element '@s1:e2'.",
  "metadata": {},
  "outcome": "acknowledged",
  "sideEffectState": "acknowledged",
  "targetRefId": "@s1:e2"
}
```

## Press

`press` is `corridor press` and `desktop_press`. `AXActionExecutor.performPress` posts one key-down and one key-up to `cghidEventTap` after the application is frontmost, and after the focused window title matches when a window was requested. Command, shift, option, and control are copied onto both events. The function modifier stays off those flags.

The return is outcome `acknowledged`, action `press`, and the message `Dispatched key combination '<combo>' to target application '<name>' (PID <pid>).` `targetRefId` is left nil, and encoding omits that field. `performPress` contains no `AXUIElementSetAttributeValue` call. The executor leaves the application's handling of the combo unread. `acknowledged` records that the two events were posted.

A failure to create the events throws `ACTION_FAILED` with reason `Failed to create CGEvent keyboard events.` An unrecognized key throws `INVALID_KEY_COMBO` with reason `Unrecognized virtual key: '<key>'.` Those throws happen before the return.

On a direct press, `<name>` is the name from `resolveApplication`. On an approved ticket, `executeTicket` builds the target with `name` `""` and the ticket locator's PID, so the acknowledged message uses that empty name.

```json
{
  "action": "press",
  "durationMs": 0,
  "isRetryable": false,
  "message": "Dispatched key combination 'cmd+c' to target application 'TextEdit' (PID 412).",
  "metadata": {},
  "outcome": "acknowledged",
  "sideEffectState": "acknowledged"
}
```

## Attribute writes

`performSetValue` writes the caller's string to `kAXValueAttribute`. Success returns outcome `confirmed`, action `set-value`, `sideEffectState` `confirmed`, and the message `Successfully set value on element '<refId>'.` `durationMs` is the time around that write. Metadata holds `refId` and `role`. The message and metadata leave the value out. Failure throws `ACTION_FAILED` with reason `Failed to set accessibility value attribute on '<refId>' (AXError: <raw>).`

`performClick` returns `confirmed` when `AXPress` or `AXConfirm` succeeds. The action is `click`.

`MockAccessibilityDriver.performType` assigns the element value in memory and returns `confirmed`, with the message `Typed text into element <refId>`. `MockAccessibilityDriver.performPress` records the key and returns `confirmed`, with the message `Pressed combo: <combo>`.

`UnverifiedAccessibilityDriver`, used on systems other than macOS, throws `unverifiedPlatform` from `performType` and `performPress` and builds no `ActionExecutionResult`.

`ActionBridge.type` and `ActionBridge.press` post key events and return a success `String`. `corridor type`, `desktop_type`, `corridor press`, and `desktop_press` call `DesktopService`, which uses the driver results above.

See [Type and set-value](type.md), [Type and focus](type-focus.md), [Clear existing text](clear.md), [Key press](press.md), and [Envelope](envelope.md).
