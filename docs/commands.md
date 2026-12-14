# Commands

LaconIQ Corridor installs as the executable `laconiq-corridor`. The command is `corridor`. This page lists the commands `Sources/laconiq-corridor/main.swift` and `Sources/LaconiqCore/CLI/CLIRunner.swift` implement.

`main.swift` starts `MCPServerEngine` when the first argument is `mcp`, or when `--mcp` appears anywhere. Every other launch goes to `CLIRunner.execute`.

A launch with no command writes the help text to standard error and exits `2`.

Successful data goes to standard output as a JSON `CommandEnvelope`: `ok`, `command`, and `data`. The encoder pretty-prints and sorts keys. `--format <value>`, `-f <value>`, `--format=<value>`, and `-f=<value>` are accepted, and the value is discarded. The output stays that JSON.

Notes go to standard error as `[INFO]`, `[WARN]`, and `[ERROR]`. An unknown command exits `2` with `INVALID_ARGUMENTS`. Flags the parser does not read are left in place and do not change the command.

## Flags read on every launch

`main.swift` and `CLIRunner` read these before the verb. They may sit before or after the verb.

- `--mock` builds `MockAccessibilityDriver` in `main.swift` and passes that driver to `CLIRunner`.
- `LACONIQ_ALLOW_KEYBOARD=1`, `--enable-keyboard`, `--allow-physical-keyboard`, or `-k` turns typing on for `type` and `press`. The `mcp` launch turns typing on by itself.
- `--session <id>`, `-s <id>`, `--session=<id>`, and `-s=<id>` set the session. The default is `default`. A bare `--session` or `-s` with no value exits `2`. `-s` is this session flag on every command, including `snapshot`.
- `--mcp` is the MCP launch, described with `mcp` below.

`snapshot`, `click`, `type`, and `set-value` also accept `--session-id <id>`. That value is the session for those four commands. `press` does not read a session flag of its own. It uses the launch session, because the service falls back to `defaultSessionId`.

An app argument is one string. `AppQuery.fromString` treats an integer as a PID, a token that contains `.` and no space as a bundle id, and anything else as a name. Pass it as `--app <app>`, `-a <app>`, or, where the command allows it, as the positional app.

Click, type, set-value, press, and focus require approval. The binary sets `requireApprovalForMutations`. The first call prints `approval_required` and exits `5`. It does not perform the action. `click`, `type`, `set-value`, and `press` accept `--approval-ticket <id>` (`-t`) to run an approved ticket. `focus` has no ticket flag. See [Approval](approval.md).

## status

```sh
corridor status
```

Calls `status(promptIfNeeded: false)`. The JSON data is `accessibility` (`granted` or `denied`), `platform`, `osVersion`, `architecture`, and `isTrusted`. Exit `0` when accessibility is granted, and `4` when it is not.

## doctor

```sh
corridor doctor
```

Uses the same permission check as `status`. The JSON data is `binaryPath`, `accessibility`, and `isTrusted`. `binaryPath` comes from `_NSGetExecutablePath`, resolved with `realpath` when that call succeeds. Exit `0` or `4`.

## permissions

```sh
corridor permissions [--prompt]
```

Calls `permissions(promptIfNeeded:)`. `--prompt` asks macOS to prompt. Without it, the command only checks. The JSON data is `accessibility`, `isGranted`, `canPrompt`, and `guidance`. Exit `0` or `4`.

## list-apps

```sh
corridor list-apps
```

Calls `listApplications()` and prints the result under `apps`.

## list-windows

```sh
corridor list-windows
```

Calls `listWindows()` and prints the result under `windows`.

## snapshot

```sh
corridor snapshot --app <app> [--depth <n>] [--max-depth <n>] [--skeleton] [--interactive-only] [--window <id>] [--session-id <id>]
```

`--app` / `-a`, or one positional app, is required. `--depth` / `-d` and `--max-depth` are integers. When both are omitted, the depth is `12`. `--skeleton` and `--interactive-only` both set skeleton mode. The parser also names `-s` as a short flag for `--skeleton`. The launch scan already takes `-s` as the session, so `-s` sets the session. `--window` / `-w` is `targetWindowId`. The command stores element refs for the session and prints the snapshot.

## click

```sh
corridor click <refId> [--headed] [--approval-ticket <id>] [--session-id <id>]
```

The ref is `--ref` / `-r`, or one positional. `--headed` is stored on the approval ticket as `headed`. A replay must use the same value, because the expected arguments include it. The click calls `performClick` with the locator. Without a ticket, the command creates a `click` ticket and exits `5`. `--approval-ticket` / `-t` runs that ticket with expected action `click`.

## type

```sh
corridor type <refId> <text> [--clear] [--approval-ticket <id>] [--session-id <id>]
```

The ref is `--ref` / `-r`, or one positional. The text is `--text`, or the remaining words that do not start with `-`, joined by spaces. `--clear` sets `clearExisting`. Without a ticket, and while approval is required, `CLIRunner` writes a `type` ticket and exits `5` before `DesktopService.type` checks the keyboard flag. Performing the ticket calls `type`, which refuses the action when typing is off. Turn typing on with the keyboard flag or `LACONIQ_ALLOW_KEYBOARD=1`.

## set-value

```sh
corridor set-value <refId> <value> [--approval-ticket <id>] [--session-id <id>]
```

The ref is `--ref` / `-r`, or one positional. The value is `--value` / `-v`, or the remaining words that do not start with `-`, joined by spaces. Without a ticket, the command creates a `set-value` ticket and exits `5`. `--approval-ticket` / `-t` runs that ticket with expected action `set-value`. This command sets an accessibility value. It does not use the keyboard flag.

## press

```sh
corridor press <combo> --app <app> [--window <id>] [--approval-ticket <id>]
```

The combo is one positional. `KeyCombo.parse` splits on `+`. A trailing `+` key is the form `cmd++`. Modifiers are `cmd` / `command` / `super` / `win` / `meta`, `shift`, `opt` / `option` / `alt`, `ctrl` / `control`, and `fn` / `function`. `--app` / `-a` is required. `--window` / `-w` must match a window id for that app. A destructive combo is refused in `CLIRunner` with `DESTRUCTIVE_SHORTCUT_BLOCKED` and exit `1`, before a ticket is created. The blocked list is in [Guardrails](guardrails.md). When the combo is allowed, `press` still requires typing to be on, and that check happens before the ticket is created. `--approval-ticket` / `-t` runs an approved ticket with expected action `press`.

## focus

```sh
corridor focus <refId>
```

The ref is positional. The parser does not read `--ref`. The session is the launch session. Without a ticket path, a required approval prints `approval_required` and exits `5`. There is no `--approval-ticket` flag on this command.

## approve

```sh
corridor approve <ticketId> [--by <name>]
```

Calls `approveTicket`. `--by` / `-b` is the approver name. When it is omitted, the name is `cli_operator`. The command marks the ticket approved. It does not click, type, set a value, press, or focus.

## reject

```sh
corridor reject <ticketId> [--reason <text>] [--by <name>]
```

Calls `rejectTicket`. `--reason` / `-r` is the reason. An omitted reason is printed as an empty string. `--by` / `-b` defaults to `cli_operator`.

## ticket

```sh
corridor ticket <ticketId>
```

Calls `getTicket`. The JSON data is `ticketId`, `action`, `refId`, `role`, `status`, `targetDigest`, `argumentsDigest`, `createdAt`, `expiresAt`, and `instructions`. Typed text is omitted. A missing ticket exits `3` with `TICKET_NOT_FOUND`.

## diff

```sh
corridor diff --app <app>
```

`--app` / `-a`, or one positional app, is required. The command takes a snapshot with default options in the launch session. It prints `diff` when that snapshot has one. Otherwise it prints a summary that this is the first snapshot for that app.

## find

```sh
corridor find --app <app> [--role <role>] [--text <text>] [--value <value>] [--id <identifier>] [--limit <n>]
```

`--app` / `-a`, or one positional app, is required. The command snapshots with default options, then calls `queryElements`. `--role` / `-r` matches role or subrole. `--text` / `-t` is applied to both the title and the description, so a node matches only when both contain the text. `--value` / `-v` matches the value. `--id` / `-i` matches the identifier. `--limit` / `-l` caps the results. When the limit is omitted, the cap is `25`. Every filter that is set has to match.

## verify

```sh
corridor verify <refId> [--expected-role <role>] [--expected-value <value>] [--expected-desc <text>]
```

The ref is `--ref` / `-r`, or one positional. The command calls `verifyState` in the launch session. The three expected flags are optional. When the ref is gone and neither an expected role nor an expected value was passed, the result can confirm that the element is absent.

## takeover

```sh
corridor takeover [--by <name>] [--reason <text>]
```

Calls `initiateTakeover` for the launch session. `--by` / `-b` is the operator id. When it is omitted, the id is `operator`. `--reason` / `-r` is optional. Mutating actions stay paused until `release-takeover`.

## release-takeover

```sh
corridor release-takeover [--checkpoint <text>]
```

Calls `releaseTakeover` for the launch session. `--checkpoint` / `-c` is optional.

## session-status

```sh
corridor session-status
```

Calls `getSessionControlStatus` for the launch session and prints that record.

## mcp

```sh
corridor mcp
corridor --mcp
```

`main.swift` starts `MCPServerEngine` when `mcp` is the first argument, or when `--mcp` is present anywhere. That launch turns typing on, still requires approval for click, type, set-value, press, and focus, and starts with no account and no broker file. If `LACONIQ_MCP_BROKER_CONTEXT` is set and the file is invalid, startup exits `1`. The default 17-tool list is in [MCP tools](tools.md); passing `--profile commander --allow-root <dir>` enables the opt-in jailed tools in [Commander profile](commander.md).

`CLIRunner` also accepts the verb `mcp` and returns `0` without starting the engine. That path is the one used when a flag sits in front of the word `mcp` and `--mcp` itself is absent, as in `corridor --session work mcp`.

## help

```sh
corridor help
corridor --help
corridor -h
```

Writes the usage text to standard error and exits `0`. The verb is `help`, `--help`, or `-h`.

## version

```sh
corridor version
corridor --version
corridor -v
```

Prints JSON for the command `version` and exits `0`. The data fields are `handshake`, `version`, `name`, `package`, `command`, `app_id`, and `page`. The verb is `version`, `--version`, or `-v`. On `set-value`, `-v` is the value flag, not this command.

## Exit codes

`CLIExitCode` defines these:

| Code | Meaning |
| --- | --- |
| 0 | The action finished, or the data was printed. `help` and `version` use this code. |
| 1 | Internal error, execution failure, or a replay the service rejected. A destructive `press` uses this code. |
| 2 | Invalid arguments, missing arguments, or an unknown command. No command also uses this code. |
| 3 | The element, window, app, or ticket was not found. |
| 4 | Accessibility permission is not granted. `status`, `doctor`, and `permissions` use this code when the check fails. |
| 5 | The action is waiting for a person to approve a ticket. |
