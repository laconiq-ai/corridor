# Missing targets

LaconIQ Corridor writes a JSON object to standard output when a terminal command cannot find its target. The process exits `3`. The printer rewrites one incoming code. Every other code is copied into the JSON as written.

## APP_NOT_FOUND becomes NOT_FOUND

`printJSONError` receives the code string for the failure. When that string is `APP_NOT_FOUND`, the field `code` is `NOT_FOUND`. The field `error_code` stays `APP_NOT_FOUND`. `message` and `error` both stay the service text, which begins with `APP_NOT_FOUND:`. `ok` is false. `exit_code` and `exitCode` are both `3`.

That incoming string is `ServiceError.applicationNotFound`. `DriverError.applicationNotFound` is mapped to the same service error first, so a missing app from the driver takes the same path. The standard-error line is written from the original service code, before this rewrite, and still contains `APP_NOT_FOUND`.

The service text tells you the next step: open the app, or run `corridor list-apps` and pass a listed PID or bundle id.

## Codes that stay as written

The rewrite is that one comparison. These missing-target codes are written in both `code` and `error_code`, and the process still exits `3`.

| Code | Where the CLI gets it | Next step in the message |
| --- | --- | --- |
| `WINDOW_NOT_FOUND` | `ServiceError.windowNotFound`, including a mapped `DriverError.windowNotFound` | Run `corridor list-windows` and pass a listed window id. |
| `ELEMENT_NOT_FOUND` | `ServiceError.elementNotFound`, including a mapped `DriverError.elementNotFound` | Capture a fresh snapshot, then retry with a new ref. |
| `SESSION_NOT_FOUND` | `ServiceError.sessionNotFound`, including a mapped `ReferenceStoreError.sessionNotFound` | Capture a snapshot in that session, then retry. |
| `TICKET_NOT_FOUND` | `ServiceError.ticketNotFound`, including a mapped `ApprovalError.ticketNotFound` | Check the id. If it expired, run the action again. |

`corridor ticket <ticketId>` also prints `TICKET_NOT_FOUND` when `getTicket` returns no ticket because the file is absent. That call passes `TICKET_NOT_FOUND` straight to the printer, so both fields stay `TICKET_NOT_FOUND`. Its message is `Approval ticket '<ticketId>' not found.`

A missing locator arrives as `ReferenceStoreError.locatorNotFound`. Mapping turns it into `ServiceError.elementNotFound` before the printer runs, so the JSON uses `ELEMENT_NOT_FOUND`.

`SESSION_EXPIRED`, `LOCATOR_EXPIRED`, and `TARGET_VERIFICATION_FAILED` also exit `3`. The printer copies each of those codes into both fields.

## Tool results

`corridor mcp` builds a failed tool result in `mapServiceError`. The service code is used for both `error.code` and `error_code`. A missing app stays `APP_NOT_FOUND` there. `WINDOW_NOT_FOUND`, `ELEMENT_NOT_FOUND`, `SESSION_NOT_FOUND`, and `TICKET_NOT_FOUND` stay as written there too.
