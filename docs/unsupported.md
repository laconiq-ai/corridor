# Unsupported approval

In LaconIQ Corridor, `desktop_approve_ticket` stays unsupported. MCP tools cannot approve tickets. A person runs `corridor approve`.

## The call

`ToolRegistry.allTools` lists seventeen tools. `desktop_approve_ticket` is not one of them, so `tools/list` leaves the name out.

A `tools/call` named `desktop_approve_ticket` reaches `dispatchToolExecution` when no broker allowlist blocks it first. The default `mcp` launch has no broker file, so the call reaches that switch. The `desktop_approve_ticket` case throws `ServiceError.unsupportedOperation` before it reads arguments. The operation is `desktop_approve_ticket`. The reason is:

`This server cannot approve its own tickets. Next: a person runs corridor approve <ticketId>, then retries with approval_ticket.`

`<ticketId>` there is the placeholder written in the source. This call has no ticket id to substitute. `approveTicket` does not run, and the ticket stays unapproved.

`ServiceError` reports the code `UNSUPPORTED_OPERATION`. Its description is:

`UNSUPPORTED_OPERATION: Operation 'desktop_approve_ticket' is unsupported: This server cannot approve its own tickets. Next: a person runs corridor approve <ticketId>, then retries with approval_ticket.`

The tool result sets `isError` to true. The text payload has `ok` false, `error.code` and `error_code` set to `UNSUPPORTED_OPERATION`, and `message` set to that description.

`canonicalizeToolName` keeps a name that already starts with `desktop_`. It rewrites `approve_ticket` and `approve-ticket` to `desktop_approve_ticket`, and that same case throws.

A broker allowlist that omits the name returns `TOOL_NOT_ALLOWLISTED` before dispatch. The ticket stays unapproved.

## Startup instructions

The `initialize` result includes an `instructions` string. That string says mutating actions require a human approval ticket, that a person runs `corridor approve <ticketId>` and the caller then retries with `approval_ticket`, and that MCP tools cannot approve tickets, while any program with shell access as the same user can.

## What a person runs

In a terminal, a person runs:

```sh
corridor approve <ticketId>
```

Use the ticket id from the earlier `approval_required` result. `CLIRunner` calls `approveTicket`. `ApprovalStore` moves a pending ticket that has not expired to status `approved` and records `approvedBy`. With no `--by`, the recorded name is `cli_operator`. Standard output is a JSON envelope for command `approve`, with `ticketId` and `status`.

Help describes that command as `Approve a pending ticket. A person runs this`. The same help says `MCP tools cannot approve tickets.` and warns that any program with shell access as this Mac user can do what that user can.

The caller then retries the original action with `approval_ticket` set to that id. That retry is the call that runs the action.
