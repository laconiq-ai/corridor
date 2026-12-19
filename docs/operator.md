# Operator path

People read **LaconIQ Corridor**.

The command is `corridor`. The executable is `laconiq-corridor`. `Sources/laconiq-corridor/main.swift` starts `MCPServerEngine` only when the first argument is `mcp`, or when `--mcp` appears anywhere. Every other launch is the operator path. That branch builds `CLIRunner` with the driver already chosen and calls `CLIRunner.execute`.

## `corridor --mock mcp`

```sh
corridor --mock mcp
```

The arguments are `--mock`, then `mcp`. The first argument is `--mock`, and `--mcp` is absent, so `MCPServerEngine` stays unstarted. `CLIRunner` strips `--mock`, sees the verb `mcp`, writes one line to standard error, and exits `0`:

```text
[INFO] Launching MCP stdio server mode. Typing is on. Handshake: laconiq-corridor 1.3.2
```

That return is the whole command. `execute` leaves before `parseCommand`, before `DesktopService`, and before the mock-driver log. Standard input stays unread. `MockAccessibilityDriver` is constructed in `main.swift` and then unused. No tool call runs.

The same return covers every operator launch whose first token, after global flags are removed, is `mcp`:

```sh
corridor --session default mcp
corridor --session=work mcp
corridor --enable-keyboard mcp
corridor --allow-physical-keyboard mcp
corridor -k mcp
corridor --format json mcp
corridor --mock --session work mcp
```

Flags removed before the verb are `--mock`, `--enable-keyboard`, `--allow-physical-keyboard`, `-k`, `--format` / `-f` (including `=` forms), and `--session` / `-s` (including `=` forms).

These launches do start `MCPServerEngine`, because `mcp` is first or `--mcp` is present. `--mock` on those launches selects `MockAccessibilityDriver` for the engine:

```sh
corridor mcp
corridor --mcp
corridor mcp --mock
corridor --mock --mcp
corridor --mcp --mock
```

## Flags on the commands below

`CLIRunner` reads the flags above before the verb. They may sit before or after the verb. A bare `--session` or `-s` with no value exits `2`.

`--mock` on a command that builds `DesktopService` keeps the `MockAccessibilityDriver` injected by `main.swift`. The runner writes this line to standard error:

```text
[INFO] Running with MockAccessibilityDriver (--mock engaged).
```

A macOS launch without `--mock` uses `MacOSAccessibilityDriver.shared`. Any other platform uses `UnverifiedAccessibilityDriver` with platform name `Unknown`.

The session defaults to `default`. `LACONIQ_ALLOW_KEYBOARD=1`, `--enable-keyboard`, `--allow-physical-keyboard`, or `-k` turns typing on for `type` and `press`. The `mcp` verb on this path sets that flag in memory and returns before a service exists, so the flag changes nothing there.

`snapshot`, `click`, `type`, and `set-value` also accept `--session-id <id>`. `press` uses the launch session.

Click, type, set-value, press, and focus require approval. The binary sets `requireApprovalForMutations`. See [Approval](approval.md).

With no arguments, and with only global flags and no verb, `CLIRunner` prints help on standard error and exits `2`. `corridor --mock` is that case. An unknown verb exits `2` with `INVALID_ARGUMENTS`.

Successful data goes to standard output as a JSON envelope: `ok`, `command`, and `data`. The encoder pretty-prints and sorts keys. `--format` is accepted and discarded. Notes go to standard error as `[INFO]`, `[WARN]`, and `[ERROR]`.

## Commands that run

### status

```sh
corridor status
```

Calls `status(promptIfNeeded: false)`. The data fields are `accessibility` (`granted` or `denied`), `platform`, `osVersion`, `architecture`, and `isTrusted`. Exit `0` when accessibility is granted, and `4` when it is not.

### doctor

```sh
corridor doctor
```

Uses the same permission check as `status`. The data fields are `binaryPath`, `accessibility`, and `isTrusted`. `binaryPath` comes from `_NSGetExecutablePath`, resolved with `realpath` when that call succeeds. Exit `0` or `4`.

### permissions

```sh
corridor permissions [--prompt]
```

Calls `permissions(promptIfNeeded:)`. `--prompt` asks macOS to prompt. The data fields are `accessibility`, `isGranted`, `canPrompt`, and `guidance`. Exit `0` or `4`.

### list-apps

```sh
corridor list-apps
```

Calls `listApplications()` and prints the result under `apps`.

### list-windows

```sh
corridor list-windows
```

Calls `listWindows()` and prints the result under `windows`.

### snapshot

```sh
corridor snapshot --app <app>
```

`--app` / `-a`, or one positional app, is required. `--depth` / `-d` and `--max-depth` set the depth. When both are omitted, the depth is `12`. `--skeleton` and `--interactive-only` set skeleton mode. The launch scan already takes `-s` as the session, so `-s` sets the session. `--window` / `-w` is the target window. The command stores element refs for the session and prints the snapshot.

### click

```sh
corridor click <refId>
```

The ref is `--ref` / `-r`, or one positional. `--headed` is stored on the ticket. Without `--approval-ticket`, the command creates a `click` ticket and exits `5`. `--approval-ticket` / `-t` runs `executeTicket` with expected action `click`.

### type

```sh
corridor type <refId> <text>
```

The ref is `--ref` / `-r`, or one positional. The text is `--text`, or the remaining words that do not start with `-`, joined by spaces. `--clear` sets `clearExisting`. Without a ticket, and while approval is required, `CLIRunner` writes a `type` ticket and exits `5` before `DesktopService.type` checks the keyboard flag. Replaying the ticket calls `type`, which refuses the action when typing is off.

### set-value

```sh
corridor set-value <refId> <value>
```

The ref is `--ref` / `-r`, or one positional. The value is `--value` / `-v`, or the remaining words that do not start with `-`, joined by spaces. Without a ticket, the command creates a `set-value` ticket and exits `5`. `--approval-ticket` / `-t` runs `executeTicket` with expected action `set-value`. This command sets an accessibility value. It leaves the keyboard flag unread.

### press

```sh
corridor press <combo> --app <app>
```

The combo is one positional. `--app` / `-a` is required. `--window` / `-w` is optional. A destructive combo is refused in `CLIRunner` with `DESTRUCTIVE_SHORTCUT_BLOCKED` and exit `1`, before a ticket exists. The blocked list is in [Guardrails](guardrails.md). When the combo is allowed, `press` checks that typing is on, and that check happens before the ticket is created. `--approval-ticket` / `-t` runs `executeTicket` with expected action `press`.

### focus

```sh
corridor focus <refId>
```

The ref is positional. The session is the launch session. A required approval prints `approval_required` and exits `5`. This command has no `--approval-ticket` flag.

### approve

```sh
corridor approve <ticketId>
```

Calls `approveTicket`. `--by` / `-b` is the approver name. When it is omitted, the name is `cli_operator`. The command marks the ticket approved. The click, type, set-value, press, or focus still waits for a later command that carries the ticket.

### reject

```sh
corridor reject <ticketId>
```

Calls `rejectTicket`. `--reason` / `-r` is the reason. An omitted reason is printed as an empty string. `--by` / `-b` defaults to `cli_operator`.

### ticket

```sh
corridor ticket <ticketId>
```

Calls `getTicket`. The data fields are `ticketId`, `action`, `refId`, `role`, `status`, `targetDigest`, `argumentsDigest`, `createdAt`, `expiresAt`, and `instructions`. Typed text is omitted. A missing ticket exits `3` with `TICKET_NOT_FOUND`.

### diff

```sh
corridor diff --app <app>
```

`--app` / `-a`, or one positional app, is required. The command takes a snapshot with default options in the launch session. It prints `diff` when that snapshot has one. Otherwise it prints a summary that this is the first snapshot for that app.

### find

```sh
corridor find --app <app>
```

`--app` / `-a`, or one positional app, is required. The command snapshots with default options, then calls `queryElements`. `--role` / `-r`, `--text` / `-t`, `--value` / `-v`, `--id` / `-i`, and `--limit` / `-l` are optional filters. `--text` is applied to both the title and the description. When `--limit` is omitted, the cap is `25`.

### verify

```sh
corridor verify <refId>
```

The ref is `--ref` / `-r`, or one positional. The command calls `verifyState` in the launch session. `--expected-role`, `--expected-value`, and `--expected-desc` are optional.

### takeover

```sh
corridor takeover
```

Calls `initiateTakeover` for the launch session. `--by` / `-b` is the operator id. When it is omitted, the id is `operator`. `--reason` / `-r` is optional. Mutating actions stay paused until `release-takeover`.

### release-takeover

```sh
corridor release-takeover
```

Calls `releaseTakeover` for the launch session. `--checkpoint` / `-c` is optional.

### session-status

```sh
corridor session-status
```

Calls `getSessionControlStatus` for the launch session and prints that record.

### help

```sh
corridor help
corridor --help
corridor -h
```

Writes the usage text to standard error and exits `0`. A launch with no verb writes that same text and exits `2`.

### version

```sh
corridor version
corridor --version
corridor -v
```

Prints JSON for the command `version` and exits `0`. The data fields are `handshake` (`laconiq-corridor 1.3.2`), `version` (`1.3.2`), `name` (`LaconIQ Corridor`), `package` (`laconiq-corridor`), `command` (`corridor`), `app_id` (`com.laconiq.corridor`), and `page` (`https://corridor.laconiq.ai`). On `set-value`, `-v` is the value flag.

## Exit codes

`CLIExitCode` defines these:

| Code | Meaning |
| --- | --- |
| 0 | The action finished, or the data was printed. `help`, `version`, and the operator `mcp` verb use this code. |
| 1 | Internal error, execution failure, or a replay the service rejected. A destructive `press` uses this code. |
| 2 | Invalid arguments, missing arguments, or an unknown command. No command also uses this code. |
| 3 | The element, window, app, or ticket was not found. |
| 4 | Accessibility permission is not granted. `status`, `doctor`, and `permissions` use this code when the check fails. |
| 5 | The action is waiting for a person to approve a ticket. |
