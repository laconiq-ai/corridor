# Approval retry

LaconIQ Corridor leaves the MCP server running while a person approves a ticket in a different process. The retry is the next `tools/call` on that same MCP process. That call sends `approval_ticket`. `corridor approve` does not run inside the MCP process.

## One MCP process

`corridor mcp` and `corridor --mcp` start one process. That process builds one desktop service with approval required, then `MCPServerEngine.run()` reads newline-delimited JSON-RPC from standard input until the input ends. Each line is one message. A `tools/call` is handled in this process, and the process stays up for the next line.

Click, type, set-value, press, and focus take that path. The first `tools/call` for one of those tools, sent without `approval_ticket`, stores a ticket and returns `approval_required`. It does not perform the action. The instructions string is:

`A person runs 'corridor approve <ticketId>' in a terminal, then retries the same action with approval_ticket.`

MCP tools cannot approve tickets. A `tools/call` named `desktop_approve_ticket` is rejected. The reason is: `This server cannot approve its own tickets. Next: a person runs corridor approve <ticketId>, then retries with approval_ticket.`

## Approve is a separate process

`corridor approve <ticketId>` is a new invocation of the executable. The arguments are not `mcp` and do not include `--mcp`, so `main.swift` builds a `CLIRunner`, runs the approve command, and exits. That process calls `approveTicket` and prints a JSON envelope with the ticket id and status `approved`. The default approver is `cli_operator`. `--by` sets another name.

Approve marks the ticket. It does not click, type, set a value, press, or focus. The MCP process is still reading standard input while this process runs and exits.

Both processes read the same ticket file:

`$TMPDIR/laconiq-corridor-<uid>/approvals/ticket-<ticketId>.json`

`<uid>` is the numeric user id of the process. When `TMPDIR` is unset, the directory is under `/tmp`. Creating the ticket also extends the matching session locator until the ticket's `expiresAt`, so the MCP process can still resolve the ref after approve exits. Press targets are synthetic locators and are not stored as element refs.

## The next tools/call

The approval retry is the next `tools/call` in the same MCP process. That call sends `approval_ticket` set to the ticket id. The handler also accepts `approvalTicket`.

The server checks the action, the ref, and the argument digest against the stored ticket, consumes the ticket, and runs the action. A consumed ticket cannot be used again.

For a click, the first call is:

```json
{"ref": "@s1:e2"}
```

The next `tools/call` in that process is:

```json
{"ref": "@s1:e2", "approval_ticket": "<ticketId>"}
```

`desktop_type`, `desktop_set_value`, `desktop_press`, and `desktop_focus` use the same shape. The retry sends the same fields as the first call, plus `approval_ticket`.

Ticket lifetime, storage, and rejection are in [Approval](approval.md).
