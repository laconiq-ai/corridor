# Warn text

People read **LaconIQ Corridor**.

An approval pause on the command writes one line to standard error. The line is the string `logWarn` passes to `stderrWriter`, plus the newline that writer appends. The literals below are the ones in `CLIRunner`.

## How the line is written

`logWarn` in [`Sources/LaconiqCore/CLI/CLIRunner.swift`](../Sources/LaconiqCore/CLI/CLIRunner.swift) prefixes the message and sends it to `stderrWriter`:

```swift
private func logWarn(_ msg: String) {
    stderrWriter("[WARN] \(msg)")
}
```

The default `stderrWriter` on `CLIRunner.init` appends a newline and writes the UTF-8 bytes:

```swift
stderrWriter: @escaping (String) -> Void = { msg in
    if let data = (msg + "\n").data(using: .utf8) {
        FileHandle.standardError.write(data)
    }
}
```

`[WARN]` and the message are joined by one space. `"\n"` is byte `0x0A`. Each message below is ASCII, so `data(using: .utf8)` returns data and `FileHandle.standardError.write` runs.

Each pause return calls `logWarn`, then `printApprovalRequired`. `printApprovalRequired` writes the approval object through `stdoutWriter`. The standard-error line from that return is the `logWarn` call. `execute` then returns `CLIExitCode.approvalRequired`, which is `5`.

When `--mock` is set, `execute` writes `[INFO] Running with MockAccessibilityDriver (--mock engaged).` before it builds `DesktopService`. That line is the mock setup. The pause return still adds the `[WARN]` line.

`<ticketId>` below is the value of `ticket.ticketId` interpolated by `\(ticket.ticketId)`. Every other character in the line is the literal in the source.

## click

With `--approval-ticket` and `-t` absent, `click` calls `service.click`. The `.approvalRequired` case is:

```swift
logWarn("Action 'click' requires human approval. Ticket created: \(ticket.ticketId)")
```

Standard error receives:

```text
[WARN] Action 'click' requires human approval. Ticket created: <ticketId>
```

## type

Two returns pass the same literal.

When the service is a `DesktopService`, `requireApprovalForMutations` is true, and `getLocator` returns a locator, the runner stores a ticket and calls:

```swift
logWarn("Action 'type' requires human approval. Ticket created: \(ticket.ticketId)")
```

When `service.type` returns `.approvalRequired`, the runner calls that same `logWarn`.

Standard error receives this line on both returns:

```text
[WARN] Action 'type' requires human approval. Ticket created: <ticketId>
```

`CLIRunner.execute` builds that `DesktopService` with `requireApprovalForMutations: true`. A `type` command on that launch, whose locator exists, takes the first return.

## set-value

With the ticket flag absent, `set-value` calls `service.setValue`. The `.approvalRequired` case is:

```swift
logWarn("Action 'set-value' requires human approval. Ticket created: \(ticket.ticketId)")
```

Standard error receives:

```text
[WARN] Action 'set-value' requires human approval. Ticket created: <ticketId>
```

## press

`press` parses the combo first. A combo whose `isDestructive` is true returns before `service.press`, and standard error receives `[ERROR] DESTRUCTIVE_SHORTCUT_BLOCKED`. With that check passed and the ticket flag absent, `press` calls `service.press`. The `.approvalRequired` case is:

```swift
logWarn("Action 'press' requires human approval. Ticket: \(ticket.ticketId)")
```

Standard error receives:

```text
[WARN] Action 'press' requires human approval. Ticket: <ticketId>
```

The press literal is `Ticket:`. The click, type, set-value, and focus literals are `Ticket created:`.

## focus

`focus` calls `service.focus`. The `.approvalRequired` case is:

```swift
logWarn("Action 'focus' requires human approval. Ticket created: \(ticket.ticketId)")
```

Standard error receives:

```text
[WARN] Action 'focus' requires human approval. Ticket created: <ticketId>
```

## A thrown approval error

`ServiceError.approvalRequired` is a thrown error. The `catch` for `ServiceError` in `execute` calls `logError("ServiceError \(err.code)")`. `err.code` for that case is `APPROVAL_REQUIRED`, so that catch writes:

```text
[ERROR] ServiceError APPROVAL_REQUIRED
```

`errorDescription` for the same case is `APPROVAL_REQUIRED: Action '<action>' requires approval. Created ticket: <ticketId>. Next: ` plus the approve instruction. That description is the `message` in the stdout object from `printJSONError`. The pause returns above use `ServiceActionResult.approvalRequired` and the `[WARN]` lines.

## MCP launch

`main.swift` starts `MCPServerEngine` when the first argument is `mcp` or any argument is `--mcp`. `desktop_click`, `desktop_type`, `desktop_set_value`, `desktop_press`, and `desktop_focus` return a dictionary when the service result is `approvalRequired`. The `message` in that dictionary is `Action '<action>' requires approval before execution.` `handleToolsCall` places that dictionary in the `tools/call` frame on standard output.

`logDiagnostic` writes `errorHandle`. Its calls are the start line in `run`, the stdin EOF line, and the notification lines. The approval cases return the dictionary. That return leaves `errorHandle` as it was. The `[WARN]` lines above are written by `CLIRunner`.
