# AXConfirm

People read LaconIQ Corridor.

`AXConfirm` is the second native click action. It runs only after `AXPress` returns something other than success. A failed `AXConfirm` does not produce an `ActionExecutionResult`.

## When it runs

`MacOSAccessibilityDriver.performClick` checks the locator with `verifyElement`, resolves the element, and calls `AXActionExecutor.performClick`. A failed check throws before either action. `AXConfirm` does not run.

`AXActionExecutor.performClick` calls `AXUIElementPerformAction` with `kAXPressAction`. When that result is `.success`, the method returns at once. `AXConfirm` does not run. The returned outcome is `confirmed`, `actionType` is `AXPress`, and the message is `Clicked element '<refId>' via native AXPress action.`

Any other `AXPress` result falls through. The method then calls `AXUIElementPerformAction` with the string `AXConfirm`.

That call is reached from `DesktopService.click` only when approval is off. With approval on, the first `corridor click` or `desktop_click` stores a ticket and returns `approval_required`. Neither action runs. The approved retry goes through `executeTicket`, which consumes the ticket and checks the live target, then calls `performClick`. `AXConfirm` can run on that retry, and only after `AXPress` is not `.success`.

`ActionBridge.click` uses the same order on an element from `RefRegistry`: `AXPress`, then `AXConfirm` when `AXPress` is not `.success`. Nothing in this tree calls `ActionBridge.click`. `corridor click` and `desktop_click` use `AXActionExecutor.performClick`. The `headed` argument on `ActionBridge.click` is unread.

`performType` performs `AXPress` and discards that result. It does not perform `AXConfirm`. The key-combination action does not perform `AXConfirm`. `MockAccessibilityDriver.performClick` does not perform `AXPress` or `AXConfirm`. On a platform other than macOS, `performClick` throws `UNVERIFIED` and does not perform `AXConfirm`.

## A successful confirm

When `AXConfirm` returns `.success`, `performClick` returns an `ActionExecutionResult` and does not throw.

- `outcome` is `confirmed`.
- `action` is `click`.
- `targetRefId` is the locator ref.
- `message` is `Clicked element '<refId>' via native AXConfirm action.`
- `isRetryable` is false.
- `sideEffectState` is `confirmed`.
- `durationMs` is the time since `performClick` started, so it includes the failed `AXPress` and the `AXConfirm`.
- `metadata` is `actionType` `AXConfirm` and `role` set to the locator role.

`DesktopService.click` wraps that value as `.executed`. `executeTicket` returns it directly. `corridor click` prints an envelope with `ok` true and `command` `click`, and exits `0`. `desktop_click` returns `isError` false, with `ok` true, `command` `click`, and the same object in `data`.

`ActionBridge.click`, if called, returns `.success` with the string `Clicked element <refId> via AXConfirm action.` That string is not the `ActionExecutionResult` above.

## A failed confirm

When `AXConfirm` is not `.success`, `performClick` does not return an `ActionExecutionResult`. `outcome` is not `confirmed`, `failed`, or `acknowledged`. The method throws `DriverError.unsupportedInputMode` with action `click`. The reason is:

`Element '<refId>' (role: <role>) does not support native AXPress (AXError <press>) or AXConfirm (AXError <confirm>). Coordinate-based pointer events are eliminated by safety policy.`

`<press>` and `<confirm>` are the raw values from the two `AXUIElementPerformAction` calls. No coordinate pointer event is posted.

`ServiceError.from` has no case for `unsupportedInputMode`. The default maps it to `internalError`, and the reason is the driver error's description:

`UNSUPPORTED_INPUT_MODE: Action 'click' cannot be performed using native accessibility. Element '<refId>' (role: <role>) does not support native AXPress (AXError <press>) or AXConfirm (AXError <confirm>). Coordinate-based pointer events are eliminated by safety policy.`

The service error people receive is `INTERNAL_ERROR`. Its description prefixes that text:

`INTERNAL_ERROR: UNSUPPORTED_INPUT_MODE: Action 'click' cannot be performed using native accessibility. Element '<refId>' (role: <role>) does not support native AXPress (AXError <press>) or AXConfirm (AXError <confirm>). Coordinate-based pointer events are eliminated by safety policy.`

The code is `INTERNAL_ERROR`, not `UNSUPPORTED_INPUT_MODE` and not `ACTION_FAILED`. The process exits `1`. The error object does not set `retryable`.

`corridor click` prints JSON with `ok` false, `code` `INTERNAL_ERROR`, `error_code` `INTERNAL_ERROR`, `message` and `error` set to that description, and `exit_code` and `exitCode` set to `1`. Standard error is `[ERROR] ServiceError: ` followed by the same description. The success envelope is not printed.

`desktop_click` returns a tool result with `isError` true. The JSON text has `ok` false, `error.code` `INTERNAL_ERROR`, `error.message` set to that description, `error_code` `INTERNAL_ERROR`, and `message` set to the same description. It does not return `ok` true or a `data` object.

On an approved retry, `executeTicket` consumes the ticket before `performClick`. A failed `AXConfirm` throws after that consume. The catch does not restore the ticket and does not invalidate it. The ticket stays consumed. A later retry of that same ticket is `TICKET_ALREADY_CONSUMED`.

`ActionBridge.click`, if called, returns `.failure(.actionFailed(...))` instead of throwing. The string is `Element does not support native AXPress or AXConfirm action. Coordinate-based pointer clicks are eliminated by security policy.` That failure omits both AX error codes. Its description is `Action execution failed: ` followed by that string. `corridor click` and `desktop_click` do not use this return value.

See [Click](click.md) and [Errors](errors.md).
