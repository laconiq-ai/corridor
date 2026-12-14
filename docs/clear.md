# Clear existing text

People read **LaconIQ Corridor**.

`clearExisting` tells type what to do with the text already in an element. It is a `Bool` on `TypeOptions`. The default is `false`.

## Default

`TypeOptions` initializes `clearExisting` to `false`, `typingIntervalMs` to `15`, and `pressReturnAfter` to `false`. `TypeOptions.default` is that initializer.

`DesktopService.type` uses `TypeOptions.default` when options are omitted. The helper `type(refId:text:)` passes `.default` and session `nil`.

`desktop_type` publishes `clearFirst` as an optional boolean. Its tool description says `clearFirst clears the field first`. The property description says `If true, clears existing field contents before typing`. A boolean `clearFirst` wins. When `clearFirst` is absent or is not a boolean, a boolean `clear` is used. Otherwise the value is `false`. The server passes `TypeOptions(clearExisting:)` with that value.

`corridor type` reads the token `--clear` with `extractFlag`. The flag has no short form. A present `--clear` is `true`. An absent `--clear` is `false`. The command passes `TypeOptions(clearExisting:)` with that value.

## Where the value is stored

The MCP launch in `main.swift` and the terminal launch in `CLIRunner` set `requireApprovalForMutations` to `true`. The first type call stores an approval ticket and returns before typing. The text already in the element stays in place. Ticket lifetime and approval rules are in [Approval](approval.md).

`DesktopService.type` puts `refId`, `text`, and `clearExisting` in the ticket arguments. The bool is stored with `String`, so the value is the string `true` or the string `false`. The metadata on that call holds `text` and `clearExisting` as those same strings. `createApprovalTicket` copies each argument into metadata, so the saved metadata also holds `refId`.

When the terminal requires approval, `CLIRunner` writes the ticket directly. Arguments and metadata both hold `refId`, `text`, and `clearExisting` as `true` or `false`.

`ApprovalStore` writes `ticket-<ticketId>.json` under `approvals` in the storage directory. That directory is `$TMPDIR/laconiq-corridor-<uid>`, and `/tmp/laconiq-corridor-<uid>` when `TMPDIR` is unset. The file's `metadata` object holds `clearExisting`. The arguments are stored as `argumentsDigest`: keys sorted, each `key=value`, joined with `&`. The digest includes `clearExisting`.

A retry reads the saved string. `executeTicket` treats `clearExisting` as true when `metadata["clearExisting"]` equals the string `true`. A missing key or any other string is false. The retry builds `TypeOptions(clearExisting:)` from that bool, so `typingIntervalMs` returns to `15` and `pressReturnAfter` returns to `false`.

The type digest covers `refId`, `text`, and `clearExisting`. The MCP retry sends `String(clearFirst)`. The terminal retry sends `String(clear)`.

## What type does with the existing text

The approved retry is the call that types.

With `--mock`, `MockAccessibilityDriver.performType` sets `isFocused` to true. When `clearExisting` is true, it assigns the element value to the typed text, replacing the previous value. When `clearExisting` is false, it appends the typed text to the current value, and a nil value counts as an empty string. It records an action named `type` with the typed text as the payload. The result is outcome `confirmed` and the message `Typed text into element <refId>`.

On macOS, `MacOSAccessibilityDriver.performType` checks that typing is enabled, re-checks the live element, and calls `AXActionExecutor.performType`. That executor reads `typingIntervalMs`. When the target application is inactive, it brings the application forward and waits 150 milliseconds. It performs `AXPress`, sets `kAXFocusedAttribute` to true, and waits 50 milliseconds. It then posts one key-down and one key-up for each character, with that character as the Unicode string, and waits `typingIntervalMs` between characters. A character whose events cannot be built is skipped. The posted events are the characters of the typed text. `clearExisting` stays unread, and the element's current accessibility value stays unassigned. The result is outcome `acknowledged`, action `type`, and the message `Dispatched typed text to element '<refId>'.`

On a system other than macOS, `performType` throws `unverifiedPlatform` before it changes an element. `clearExisting` stays unread there.
