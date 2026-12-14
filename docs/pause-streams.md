# Pause streams

People read **LaconIQ Corridor**.

An approval pause on the command launch writes one `[WARN]` line to stderr, then the approval JSON object to stdout. stderr is standard error. stdout is standard output. An approval pause on the MCP launch writes the `tools/call` frame to stdout. That return writes nothing to stderr.

## Command launch

[`Sources/laconiq-corridor/main.swift`](../Sources/laconiq-corridor/main.swift) builds `CLIRunner(driver:)` when the arguments omit `--mcp` and the first argument is anything other than `mcp`. That initializer keeps the default `stdoutWriter` and `stderrWriter`. `execute` returns `5` from `CLIExitCode.approvalRequired` after the writes below. The comment on that case reads "Action paused pending human approval (prints ticket ID)."

Each pause return calls `logWarn`, then `printApprovalRequired`.

`logWarn` in [`Sources/LaconiqCore/CLI/CLIRunner.swift`](../Sources/LaconiqCore/CLI/CLIRunner.swift) passes `[WARN] ` plus the message to `stderrWriter`. The default writer appends a newline (`0x0A`) and writes those UTF-8 bytes to `FileHandle.standardError`. These messages are ASCII, so that write runs. The stderr call on each pause return is that one `logWarn`.

`printApprovalRequired` builds the object with `ok` false and `status` `approval_required`. `JSONSerialization.data(withJSONObject:options:)` encodes it with `.sortedKeys` and `.prettyPrinted`. The encoded text ends at `}`. The default `stdoutWriter` is `print`, which writes that text to stdout and then a newline. The keys are listed in [Paused](paused.md).

`logWarn` runs before `printApprovalRequired`. If encoding throws, the `try?` skips `stdoutWriter`. The stderr line is already written, and `execute` still returns `5`.

When `--mock` is set, `execute` writes `[INFO] Running with MockAccessibilityDriver (--mock engaged).` before it builds `DesktopService`. That line is the mock setup. The pause return still adds the `[WARN]` line.

`<ticketId>` below is `ticket.ticketId`.

- `click` without `--approval-ticket` or `-t`, when the result is `approvalRequired`. stderr is `[WARN] Action 'click' requires human approval. Ticket created: <ticketId>`.
- `set-value` without a ticket, when the result is `approvalRequired`. stderr is `[WARN] Action 'set-value' requires human approval. Ticket created: <ticketId>`.
- `focus`, when the result is `approvalRequired`. stderr is `[WARN] Action 'focus' requires human approval. Ticket created: <ticketId>`.
- `press` without a ticket, when the result is `approvalRequired`. stderr is `[WARN] Action 'press' requires human approval. Ticket: <ticketId>`. This line says `Ticket:`. The other four say `Ticket created:`.
- `type` without a ticket, when the service is `DesktopService`, `requireApprovalForMutations` is true, and the locator exists. The runner creates the ticket, then writes stderr `[WARN] Action 'type' requires human approval. Ticket created: <ticketId>` and the stdout object. The command launch uses `DesktopService` with that flag true, so this is the `type` pause that launch takes when the locator exists.
- `type` when `service.type` returns `approvalRequired`. stderr is the same `type` line, and stdout is the same object.

`click`, `type`, `set-value`, and `press` with `--approval-ticket` or `-t` call `executeTicket`. Those calls are the resume, and they are outside this pause return.

## MCP launch

`main.swift` starts `MCPServerEngine` when the first argument is `mcp` or any argument is `--mcp`. The engine uses `FileHandle.standardOutput` as `outputHandle` and `FileHandle.standardError` as `errorHandle`.

`desktop_click`, `desktop_type`, `desktop_set_value`, `desktop_press`, and `desktop_focus` return a dictionary when the service result is `approvalRequired`. `ok` is false and `status` is `approval_required`. `handleToolsCall` passes that dictionary to `encodeToolResult` with `isError` false. `processMessage` returns those bytes. `run` sends them through `writeStdoutFrame`, which writes the bytes and one line feed (`0x0A`) to `outputHandle`.

`logDiagnostic` is the writer for `errorHandle`. Its call sites are the start line in `run`, the stdin EOF line, and the notification lines. `handleToolsCall` and `dispatchToolExecution` do not call it. The approval return adds no bytes to stderr.

`run` has already written this line before any request:

`[LACONIQ_MCP] [<timestamp>] Starting MCPServerEngine on standard input/output...`

That line is the engine start. The pause return leaves it as the stderr already written at start. The `[WARN]` lines above are written by `CLIRunner`. The MCP launch constructs `MCPServerEngine`.
