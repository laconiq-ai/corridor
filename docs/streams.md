# Streams

LaconIQ Corridor writes results to stdout and notes to stderr. stdout is standard output. stderr is standard error. The executable is `laconiq-corridor`. The command is `corridor`.

A result is the JSON a caller parses. A note is a prefixed line for a person reading the terminal. Usage text is also stderr, and it has no prefix.

## Command results on stdout

`CLIRunner` sends results through `stdoutWriter`. The process default is `print`, which writes the text and a newline to stdout. The JSON is pretty-printed, so one result can span several lines. Keys are sorted.

A completed command prints a `CommandEnvelope`. `ok` is true, `command` is the verb, and `data` is the payload. The verbs are:

`version`, `status`, `doctor`, `permissions`, `list-apps`, `list-windows`, `snapshot`, `click`, `type`, `set-value`, `press`, `focus`, `approve`, `reject`, `ticket`, `diff`, `find`, `verify`, `takeover`, `release-takeover`, and `session-status`.

`version`, `--version`, and `-v` print that envelope. `data.handshake` is `laconiq-corridor 1.3.1`.

`click`, `type`, `set-value`, `press`, and `focus` print a different object when the action is waiting on a person. `ok` is false and `status` is `approval_required`. The object includes the ticket id, the action, the digests, the expiry, and the approve instruction. The process exits `5`.

A failure prints an object with `ok` false and the fields `code`, `error_code`, `message`, `error`, `exit_code`, and `exitCode`. When the service code is `APP_NOT_FOUND`, `code` in that object is `NOT_FOUND` and `error_code` stays `APP_NOT_FOUND`.

`corridor ticket <id>` prints that failure object with `TICKET_NOT_FOUND` and exits `3` when the id is unknown. stderr receives no note for that miss.

`permissions` prints the envelope and writes no note. `status` and `doctor` print the envelope after the `[INFO]` note below. They exit `0` when Accessibility is granted and `4` when it is denied. The envelope is printed in both cases.

If encoding fails, that object is not written.

## Command notes on stderr

`stderrWriter` writes the note plus a newline to stderr. `CLIRunner` adds one prefix. When a command writes a note and a result, the note is written first.

### `[INFO]`

- `Running with MockAccessibilityDriver (--mock engaged).` when `--mock` is set and `CLIRunner` is about to build `DesktopService` for a command.
- `Accessibility permission: granted` or `Accessibility permission: denied`, from `status`.
- `Accessibility trust: granted` or `Accessibility trust: denied`, from `doctor`.
- `Launching MCP stdio server mode. Typing is on. Handshake: laconiq-corridor 1.3.1` when the verb `mcp` is handled inside `CLIRunner`. That path is [The mcp verb in CLIRunner](#the-mcp-verb-in-clirunner).

### `[WARN]`

These notes are written when a ticket is created. The approval object follows on stdout.

- `Action 'click' requires human approval. Ticket created: <ticketId>`
- `Action 'type' requires human approval. Ticket created: <ticketId>`
- `Action 'set-value' requires human approval. Ticket created: <ticketId>`
- `Action 'press' requires human approval. Ticket: <ticketId>`
- `Action 'focus' requires human approval. Ticket created: <ticketId>`

The `press` note says `Ticket:`. The other four say `Ticket created:`.

### `[ERROR]`

Each line is paired with the failure object on stdout.

- `Missing value for option '--session'`
- `Missing required argument: <arg>`
- `Unknown command: '<cmd>'. Run with --help for usage.`
- `Unexpected error during parsing: <description>`
- `No accessibility driver available on this platform.`
- `Failed to initialize DesktopService: <description>`
- `DESTRUCTIVE_SHORTCUT_BLOCKED`
- `ServiceError <code>`
- `DriverError <code>`
- `ApprovalError <code>`
- `ReferenceStoreError <code>`
- `Execution error INTERNAL_ERROR`

`ServiceError`, `DriverError`, `ApprovalError`, and `ReferenceStoreError` put the mapped code after the word. The stdout object carries that code, the message, and the exit code.

## Usage text on stderr

`printHelp` writes the usage block through `stderrWriter`. The block contains the handshake, the command list, and the exit codes. It has no `[INFO]`, `[WARN]`, or `[ERROR]` prefix.

No arguments, or only global flags and no verb, write that block and exit `2`.

`help`, `--help`, and `-h` write the same block and exit `0`.

## MCP results on stdout

`main.swift` starts `MCPServerEngine` when the first argument is `mcp`, or when any argument is `--mcp`. The engine reads newline-delimited JSON-RPC from stdin. `writeStdoutFrame` writes each response to stdout as compact JSON bytes, then one line feed (`0x0A`). One response is one line.

A request includes an `id` key. The id may be a string, a number, or null. The response frame echoes it.

These methods produce a result frame:

- `initialize`
- `ping`, whose result is an empty object
- `tools/list`
- `tools/call`

A `tools/call` outcome stays in that result frame on stdout. A completed call has `result.isError` false. A denied call, an audit-write failure, and a desktop failure have `result.isError` true, and the text inside `result.content` has `ok` false. An approval pause is also that frame, with `result.isError` false. Its text has `ok` false and `status` `approval_required`.

Dictionary results use sorted keys. A protocol error is a `JSONRPCResponse` from `JSONEncoder`, then the same line feed. That frame is written when the body is not JSON, the body is not JSON-RPC 2.0, the method is neither `initialize` nor `ping` while the server is still uninitialized, the method is unknown, `tools/call` has no `name`, or a tool list or tool payload fails to serialize.

A message with no `id` key is a notification. `processMessage` returns no bytes, so stdout gains no frame.

A blank line is skipped. A read that returns no bytes ends the loop. The process then exits `0`.

## MCP notes on stderr

`logDiagnostic` writes this line to stderr:

`[LACONIQ_MCP] [<timestamp>] <message>`

`<timestamp>` comes from `ISO8601DateFormatter` at the time of the note. The message is one of:

- `Starting MCPServerEngine on standard input/output...` when `run` starts
- `Received initialized notification. Server is active.` for notification method `notifications/initialized` or `initialized`
- `Request cancellation received.` for notification method `notifications/cancelled` or `$/cancelRequest`
- `Absorbed notification: <method>` for any other notification
- `Standard input EOF reached. Exiting engine loop.` when stdin ends

On a start that reaches `run`, the first stderr line is the `Starting MCPServerEngine` note.

Startup can stop before `run`. `main.swift` then writes one stderr line and exits `1`:

- `[LACONIQ_BROKER_FATAL] <description>` when `LACONIQ_MCP_BROKER_CONTEXT` is set, non-empty, and `BrokerContext.loadFromEnvironment()` throws
- `[LACONIQ_FATAL] Audit logging could not start: <description> Next: confirm this user can write the temporary directory, then start again.`
- `[LACONIQ_FATAL] Desktop service could not start: <description> Next: read the reason, fix it, then start again.`

`AuditEmitter` appends tool records to `audit.jsonl` in the storage directory `$TMPDIR/laconiq-corridor-<uid>` (`/tmp/laconiq-corridor-<uid>` when `TMPDIR` is unset). That file is the audit log.

## The mcp verb in CLIRunner

`main.swift` uses `CLIRunner` when the first argument is something other than `mcp` and `--mcp` is absent. If the verb that remains is `mcp`, `CLIRunner` writes this stderr note and exits `0`:

`[INFO] Launching MCP stdio server mode. Typing is on. Handshake: laconiq-corridor 1.3.1`

`corridor --session work mcp` and `corridor --mock mcp` take this path. stdout receives no result. `CLIRunner` returns before `MCPServerEngine.run`, so stderr has this `[INFO]` line and no `[LACONIQ_MCP]` line.

`corridor mcp` and any argument list that includes `--mcp` run `MCPServerEngine` from `main.swift`. stderr then receives `[LACONIQ_MCP]` notes. `--mock` on that launch selects `MockAccessibilityDriver` in `main.swift`. The `[INFO] Running with MockAccessibilityDriver (--mock engaged).` line is written only by `CLIRunner`.
