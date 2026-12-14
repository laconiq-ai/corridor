# Exit codes

LaconIQ Corridor ends with a process exit code from 0 through 5. `Sources/laconiq-corridor/main.swift` chooses the launch. Arguments that contain `--mcp`, or a first argument of `mcp`, start the MCP server and then call `exit`. Every other launch builds a `CLIRunner` and calls `exit` with the `Int32` from `execute`.

`CLIExitCode` in `Sources/LaconiqCore/CLI/CLIRunner.swift` names the six values. A thrown `ServiceError` returns `ServiceError.exitCode` from `Sources/LaconiqCore/Service/ServiceTypes.swift`. A thrown `DriverError`, `ApprovalError`, or `ReferenceStoreError` is converted with `ServiceError.from` and then uses that same switch. Any other thrown error returns 1.

The help text and the comments on `CLIExitCode` give each value a one-line label. The process uses the returns below. Four cases in `ServiceError` sit under a different number in the comments above the enum than in the `exitCode` switch: `targetVerificationFailed` returns 3, and `destructiveShortcutBlocked`, `pilotKeyboardDisabled`, and `auditRecordingFailed` return 1.

A JSON error on standard output includes `exit_code` and `exitCode`. For a caught service error those fields use `CLIExitCode(rawValue:)`, which covers 0 through 5, so they match the process code. The `code` field rewrites `APP_NOT_FOUND` to `NOT_FOUND`. `error_code` keeps `APP_NOT_FOUND`. The process code stays 3.

## MCP launch

This launch exits 0 or 1.

The process exits 0 after `MCPServerEngine.run()` returns. The loop returns when standard input reaches EOF, or when the engine state is shutdown.

The process exits 1 and writes one line to standard error when startup throws:

- `LACONIQ_MCP_BROKER_CONTEXT` is set to a non-empty value and `BrokerContext.loadFromEnvironment()` throws. The line starts with `[LACONIQ_BROKER_FATAL]`. An unset or empty variable skips the broker file. That launch uses no broker file and no account.
- `AuditEmitter()` throws. The line starts with `[LACONIQ_FATAL] Audit logging could not start:`.
- `DesktopService` initialization throws. The line starts with `[LACONIQ_FATAL] Desktop service could not start:`.

A tool failure on this launch stays in the JSON-RPC response and leaves the process running. Exit codes 2, 3, 4, and 5 are set by the command launch.

## 0

The command launch returns 0 when the command finishes and prints its result.

- `help`, `--help`, and `-h` print help on standard error and return 0.
- `version`, `--version`, and `-v` print the handshake, version, name, package, command, app id, and page, and return 0.
- `status`, `doctor`, and `permissions` return 0 when `isGranted` is true.
- `list-apps`, `list-windows`, `snapshot`, `diff`, `find`, `verify`, `approve`, `reject`, `takeover`, `release-takeover`, and `session-status` return 0 when the service call returns.
- `ticket` returns 0 when a ticket record exists.
- `click`, `type`, `set-value`, `press`, and `focus` return 0 when `--approval-ticket` is accepted and `executeTicket` returns, or when the service result is `executed`.
- `diff` returns 0 when no earlier snapshot exists. It prints an empty diff summary.
- `verify` returns 0 when the live state does not match. The mismatch is the JSON result. A driver failure inside verify is caught in the service and returned as a result, so the process still exits 0.

`CLIRunner` returns 0 as soon as it sees `--mcp` or a first command token of `mcp`, and it does not start the server from that return. The executable takes the MCP launch when `--mcp` is present or when `mcp` is the first argument, so `corridor mcp` and `corridor --mcp` are that launch. The runner's early 0 is the process result when `mcp` appears later and `--mcp` is absent.

## 1

The command launch returns 1 in these cases before the service switch:

- `DesktopService` initialization throws inside `CLIRunner`. The JSON code is `INTERNAL_ERROR`.
- `CLIRunner` has no driver, `--mock` is absent, and `resolveNativeDriver()` returns nil. The JSON code is `INTERNAL_ERROR`. The executable always passes a driver into `CLIRunner`: the macOS driver, `MockAccessibilityDriver` when `--mock` is present, or `UnverifiedAccessibilityDriver` on any other operating system.
- `press` parses a destructive combo and returns 1 before it reads an approval ticket or calls the service. The JSON code is `DESTRUCTIVE_SHORTCUT_BLOCKED`. `KeyCombo.isDestructive` is true for Command-Q, Command-W, Command-Option-Escape, Control-Command-Q, and Control-Option-Delete or Backspace.
- The thrown error is something other than `ServiceError`, `DriverError`, `ApprovalError`, or `ReferenceStoreError`. The JSON code is `INTERNAL_ERROR`.

`ServiceError.exitCode` returns 1 for these conditions:

- `tamperedTargetDigest` or `tamperedArgumentsDigest`: at resume, the stored target digest or arguments digest differs from the digest computed for the call.
- `ticketAlreadyConsumed`: the ticket was already used, so replay is rejected.
- `ticketRejected`: resume of a rejected ticket.
- `ticketInvalidated`: the ticket was invalidated. Live verification can invalidate the ticket and then throw `targetVerificationFailed`, and that thrown error exits 3.
- `lockAcquisitionFailed`: the exclusive file lock for a ticket cannot be taken.
- `actionExecutionFailed`: the driver reports that the action failed, or a session lock is held by a different caller and has not expired.
- `storageIOError`: session or ticket storage I/O failed. A ticket id that already exists on disk is mapped to this case.
- `serializationError`: session or ticket JSON could not be read or written.
- `internalError`: a driver error with no specific case in `ServiceError.from`. Those driver cases are `unverifiedPlatform`, `elementNotActionable`, `timeout`, `internalError`, and `unsupportedInputMode`. `ReferenceStoreError.capacityExceeded` maps here too. On a launch that is not macOS and does not pass `--mock`, `list-apps`, `list-windows`, `snapshot`, and the action commands throw `unverifiedPlatform` and exit 1.
- `destructiveShortcutBlocked`: `press`, or ticket resume of `press`, when the combo is destructive. The command path returns 1 from `CLIRunner` for the same combos before the service runs.
- `pilotKeyboardDisabled`: `type` or `press` runs while `allowPhysicalKeyboard` is false. The command launch turns typing on with `--enable-keyboard`, `--allow-physical-keyboard`, `-k`, or `LACONIQ_ALLOW_KEYBOARD=1`. The MCP launch turns typing on itself. A `type` command without a ticket takes the approval path in the next section and exits 5 when the locator exists. Resume with `--approval-ticket` reaches this check.
- `auditRecordingFailed`: the switch returns 1. No call site constructs this case.
- `humanTakeoverActive`: the session control state is human takeover. `click`, `type`, `set-value`, `press`, `focus`, and ticket resume check this before they create or consume a ticket, so the process exits 1.

## 2

The command launch returns 2 while it is still parsing:

- The process is started with no arguments, or with only global flags and no command. Help is printed on standard error. `corridor --mock` is this case. `help` and `version` are commands and exit 0.
- `--session` or `-s` has no following value. `--session=<id>` and `-s=<id>` supply the value.
- The command name is unknown.
- A required argument is missing. `snapshot`, `diff`, and `find` need an app. `click`, `focus`, and `verify` need a ref. `type` needs a ref and text. `set-value` needs a ref and a value. `press` needs a combo and `--app`. `approve`, `reject`, and `ticket` need a ticket id.

`ServiceError.exitCode` returns 2 for these conditions:

- `missingArgument`: `press` inside the service has no app name. The command parser already requires `--app`.
- `invalidParameter`, `invalidSessionId`, or `invalidTicketId`.
- `invalidKeyCombo`: `KeyCombo.parse` rejects a bad modifier, a leading or trailing `+`, an empty token, more than one key, or a combo with no key.
- `ambiguousApplication`: more than one running app matches the name. The message asks for a PID or bundle id.
- `unsupportedOperation`: ticket resume of an action other than click, set-value, focus, type, or press.
- `invalidStatusTransition`: `approve` or `reject` when the ticket status is not `pending`. `approve` of a pending ticket that is already past `expiresAt` exits 5, after the store writes status `expired`.
- `actionMismatch` or `targetMismatch`: ticket resume where the command action or ref differs from the stored ticket.
- `sessionScopeMismatch`: ticket resume where the caller's session id differs from the ticket's session id. `press` resume from the command runner passes no session id, so this comparison is skipped for that command.
- `callerScopeMismatch` or `spaceScopeMismatch`: the call supplies a caller id or space id, the ticket stored one, and the two differ. The command runner passes neither, so these two comparisons are skipped on this launch.

## 3

`ticket <id>` returns 3 when `getTicket` returns nil. The JSON code is `TICKET_NOT_FOUND`. A throw from `getTicket` uses the mapped code for that error. A ticket file that is a symbolic link exits 4. A ticket file owned by another user exits 4. Unreadable ticket JSON exits 1.

`ServiceError.exitCode` returns 3 for these conditions:

- `applicationNotFound`: the app query matches nothing running.
- `windowNotFound`: the window id is missing.
- `elementNotFound`: the ref is missing from the session. `resolveLocator` also throws this when the reference store reports `sessionNotFound` or `locatorNotFound`. A `type` command that reads the store directly maps `sessionNotFound` to exit 3 through `ServiceError.from`.
- `sessionNotFound` or `sessionExpired`: the session is missing or past its expiry. Sessions last 15 minutes.
- `locatorExpired`: the locator is past its expiry. Locators last 15 minutes, the same window as approval tickets.
- `ticketNotFound`: `approve`, `reject`, or ticket resume when the ticket file is absent.
- `targetVerificationFailed`: live verification of the stored element fails. Self-heal throws the same error when the locator has no window, when the candidate count is anything other than one, or when the healed candidate fails verification.

## 4

`status`, `doctor`, and `permissions` return 4 when `isGranted` is false. They still print a JSON envelope on standard output. `doctor` uses the same status check as `status`. `permissions --prompt` asks the driver to prompt, then uses the same granted check.

On a launch that is not macOS and does not pass `--mock`, `checkPermissions` returns `isGranted` false, so those three commands exit 4. The other commands on that launch throw `unverifiedPlatform` and exit 1.

`ServiceError.exitCode` returns 4 for these conditions:

- `permissionDenied`: the driver refused because Accessibility is not granted.
- `storagePermissionDenied`: a storage directory mode is not `0700`, a storage file mode is not `0600`, or a ticket file is a symbolic link.
- `insecureStorage`: a storage directory or file is owned by another user, or its file type is rejected. A ticket file owned by another uid maps here.

## 5

The command launch sets `requireApprovalForMutations` to true.

`click`, `set-value`, `press`, and `focus` without `--approval-ticket` return 5 when the service result is `approvalRequired`. Standard output is the approval payload, with `ok` false, `status` `approval_required`, and the ticket id. Standard error gets a warning.

`type` without `--approval-ticket` returns 5 when the service object is `DesktopService`, approval is required, and the locator exists. The runner creates the ticket and returns 5. A missing locator exits 3. Resume with `--approval-ticket` goes through `executeTicket`. That resume exits 1 with `pilotKeyboardDisabled` when typing is off.

The executable's command launch uses `DesktopService`. A service stand-in that returns `approvalRequired` for `click`, `set-value`, `press`, `focus`, or `type` also produces exit 5.

`ServiceError.exitCode` returns 5 for these conditions:

- `approvalRequired`: the service created a ticket and paused the action.
- `ticketNotApproved`: resume while the ticket status is not approved.
- `ticketExpired`: the ticket is past `expiresAt`. Tickets last 15 minutes. `approve` of a pending expired ticket throws this after it saves status `expired`.
