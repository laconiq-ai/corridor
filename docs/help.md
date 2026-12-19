# Help

LaconIQ Corridor prints one help text for `corridor help`, `corridor --help`, and `corridor -h`. All three write that text to standard error and exit 0. Standard output stays empty.

`printHelp()` in `Sources/LaconiqCore/CLI/CLIRunner.swift` builds the text. `parseCommand` treats `help`, `--help`, and `-h` as the same verb. The handshake, package, command, app id, and page come from `CorridorIdentity` in `Sources/LaconiqCore/CorridorIdentity.swift`. The handshake is `laconiq-corridor 1.3.2`. The writer appends one newline and writes the text to standard error. The usage line is always `corridor <command> [options]`. Invoking the binary as `laconiq-corridor` prints the same text.

Words after `help`, `--help`, or `-h` are left unread. `corridor help extra` still prints this text and exits 0. Flags that the runner removes before the verb may sit on the same launch: `--mock`, `--enable-keyboard`, `--allow-physical-keyboard`, `-k`, and `--session <id>` or `-s <id>` (including the `--session=<id>` and `-s=<id>` forms). The help text still prints, and the exit is still 0.

A launch with no command prints the same text and exits 2. A bare `corridor` does that. So does a launch whose only arguments are those flags. `--format` and `-f` are in that set too. A following value is discarded, including `--format=<value>` and `-f=<value>`. `corridor --format help` takes `help` as the format value, then prints this text and exits 2 because no command is left. `corridor --session --help` takes `--help` as the session id and does the same.

`Sources/laconiq-corridor/main.swift` starts the MCP server when `--mcp` appears anywhere, or when the first argument is `mcp`. `corridor --help --mcp` and `corridor mcp --help` start the server.

A `--session` or `-s` with no value exits 2. Standard error gets `[ERROR] Missing value for option '--session'`. Standard output gets an `INVALID_ARGUMENTS` JSON error. `corridor --help --session` takes that path. An unknown command also exits 2. Standard error gets `[ERROR] Unknown command: '<name>'. Run with --help for usage.`

## What it prints

```
laconiq-corridor 1.3.2
LaconIQ Corridor: free local Mac accessibility tool and MCP server

Package: laconiq-corridor
Command: corridor
App id: com.laconiq.corridor
Page: https://corridor.laconiq.ai

mcp starts with no account and no broker file. Typing is on for that launch.
Click, type, set-value, press, and focus still require a human approval ticket.
MCP tools cannot approve tickets. A person approves in the dashboard or with corridor approve.
Any program with shell access as this Mac user can do what that user can, so do not
give agents unsupervised shell access if approvals matter. Destructive shortcuts stay blocked.
LACONIQ_MCP_BROKER_CONTEXT is optional. If it is set and the file is invalid, startup fails.
Tickets and element locators stay valid for 15 minutes.

USAGE:
  corridor <command> [options]

COMMANDS:
  up [--workspace <dir>] [options]          One-command setup: workspace grant, AI app configs, dashboard
  down                                      Stop the local Permissions Dashboard that up started
  status                                    Show platform and whether accessibility control is trusted
  doctor                                    Report this binary path and Accessibility trust
  permissions [--prompt]                    Check accessibility control, or ask macOS to prompt
  list-apps                                 List running applications that have a name
  list-windows                              List on-screen windows with title, PID, and bounds
  snapshot --app <Name> [options]           Capture an accessibility tree and store @ref IDs
  click <refId> [options]                   Press an element with AXPress or AXConfirm
  type <refId> <text> [options]             Type text. Typing is on for mcp; other commands need --enable-keyboard
  set-value <refId> <value> [options]       Set an accessibility value without keystrokes
  press <combo> --app <Name> [options]      Send a key combo to one named application
  focus <refId> [options]                   Set the accessibility focused attribute
  approve <ticketId>                        Approve a pending ticket. A person runs this
  reject <ticketId> [--reason <text>]       Reject a pending ticket so it cannot be used
  ticket <ticketId>                         Read ticket status and digests. Typed text is omitted
  diff --app <Name>                         Compare a new snapshot with the previous one
  find --app <Name> [options]               Return elements that match every filter that is set
  verify <refId> [options]                  Compare a stored locator with the live element
  takeover [--session <id>] [--by <name>]   Pause mutating actions until a person releases takeover
  release-takeover [--session <id>]         Resume mutating actions after takeover
  session-status [--session <id>]           Read the session control state and lock holder
  audit-verify                              Verify the SHA-256 hash chain of audit.jsonl
  cleanup                                   Purge expired approval tickets and session locators
  handover [--grant|--revoke-grant|--status] Manage bounded shared-desktop handover consent
  setup-agents [--allow-root <dir>] [...]   Configure MCP entries for Claude, Gemini, Codex, Cursor, AGY
  permissions list|grant|revoke|revoke-all  Manage time-boxed workspace grants (a person runs this)
  memory list|set|delete                    Manage opt-in workspace setup notes
  version                                   Print version and handshake
  mcp                                       Launch the MCP server. Typing is on. Handshake: laconiq-corridor 1.3.2

GLOBAL OPTIONS:
  --mock                                    Run against the in-memory mock driver
  --mcp                                     Launch the MCP server. Typing is on
  --profile <accessibility|commander>       Capability profile (default: accessibility)
  --allow-root <dir>                        Allowed directory jail (required for --profile commander)
  --enable-keyboard, --allow-physical-keyboard, -k
                                            Turn typing on. mcp already does this
  --session <id>, -s <id>                   Session namespace (default: "default")
  --format json                             Structured output format (default: json)
  --help, -h                                Print this help message
  --version, -v                             Print version and handshake (laconiq-corridor 1.3.2)

DOCUMENTED EXIT CODES:
  0: Success (action confirmed or data retrieved)
  1: Internal error, execution failure, or replay rejection
  2: Invalid arguments / usage error / syntax error
  3: Target element, window, app, or ticket not found
  4: Missing OS permissions (Accessibility permission not granted)
  5: Approval required (action paused pending human approval)
```

## Commands

The `COMMANDS` block lists these thirty-seven lines, in this order. The parser also accepts the verb `help`, which sits outside this list, and `quickstart`, which runs `up`.

- `up [--workspace <dir>] [options]`. One-command setup: workspace grant, AI app configs, dashboard.
- `down`. Stop the local Permissions Dashboard that up started.
- `status`. Show platform and whether accessibility control is trusted.
- `doctor`. Report this binary path and Accessibility trust.
- `permissions [--prompt]`. Check accessibility control, or ask macOS to prompt.
- `list-apps`. List running applications that have a name.
- `list-windows`. List on-screen windows with title, PID, and bounds.
- `snapshot --app <Name> [options]`. Capture an accessibility tree and store @ref IDs.
- `click <refId> [options]`. Press an element with AXPress or AXConfirm.
- `type <refId> <text> [options]`. Type text. Typing is on for mcp; other commands need --enable-keyboard.
- `set-value <refId> <value> [options]`. Set an accessibility value without keystrokes.
- `press <combo> --app <Name> [options]`. Send a key combo to one named application.
- `focus <refId> [options]`. Set the accessibility focused attribute.
- `approve <ticketId>`. Approve a pending ticket. A person runs this.
- `reject <ticketId> [--reason <text>]`. Reject a pending ticket so it cannot be used.
- `ticket <ticketId>`. Read ticket status and digests. Typed text is omitted.
- `diff --app <Name>`. Compare a new snapshot with the previous one.
- `find --app <Name> [options]`. Return elements that match every filter that is set.
- `verify <refId> [options]`. Compare a stored locator with the live element.
- `takeover [--session <id>] [--by <name>]`. Pause mutating actions until a person releases takeover.
- `release-takeover [--session <id>]`. Resume mutating actions after takeover.
- `session-status [--session <id>]`. Read the session control state and lock holder.
- `audit-verify`. Verify the SHA-256 hash chain of audit.jsonl.
- `cleanup`. Purge expired approval tickets and session locators.
- `handover [--grant|--revoke-grant|--status]`. Manage bounded shared-desktop handover consent.
- `setup-agents [--allow-root <dir>] [...]`. Configure MCP entries for Claude, Gemini, Codex, Cursor, AGY.
- `permissions list|grant|revoke|revoke-all`. Manage time-boxed workspace grants (a person runs this).
- `memory list|set|delete`. Manage opt-in workspace setup notes.
- `version`. Print version and handshake.
- `mcp`. Launch the MCP server. Typing is on. Handshake: `laconiq-corridor 1.3.2`.

## Global options

The `GLOBAL OPTIONS` block lists these lines.

- `--mock`. Run against the in-memory mock driver.
- `--mcp`. Launch the MCP server. Typing is on.
- `--profile <accessibility|commander>`. Capability profile (default: accessibility).
- `--allow-root <dir>`. Allowed directory jail (required for --profile commander).
- `--enable-keyboard`, `--allow-physical-keyboard`, `-k`. Turn typing on. mcp already does this.
- `--session <id>`, `-s <id>`. Session namespace (default: "default").
- `--format json`. Structured output format (default: json).
- `--help`, `-h`. Print this help message.
- `--version`, `-v`. Print version and handshake (`laconiq-corridor 1.3.2`).

`version`, `--version`, and `-v` print version JSON and exit 0.

## Exit codes

The text ends with these codes.

- `0`. Success (action confirmed or data retrieved).
- `1`. Internal error, execution failure, or replay rejection.
- `2`. Invalid arguments / usage error / syntax error.
- `3`. Target element, window, app, or ticket not found.
- `4`. Missing OS permissions (Accessibility permission not granted).
- `5`. Approval required (action paused pending human approval).

`corridor help` and `corridor --help` exit 0. A launch that prints the same text because no command was given exits 2.
