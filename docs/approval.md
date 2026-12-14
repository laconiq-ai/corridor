# Approval

LaconIQ Corridor lets a person approve a pending ticket. MCP tools cannot approve tickets. A person approves in the Permissions Dashboard or with `corridor approve`. Any program with shell access on the same Mac, running as the same user, can do what that user can, including approving tickets through the dashboard, so do not give agents unsupervised shell access if approvals matter.

On the MCP launch, click, type, set-value, press, and focus are configured with approval required. The first call stores a ticket and returns `approval_required`. It does not perform the action. A person approves it with the command. The agent retries the same tool with `approval_ticket` set to that id.

`desktop_approve_ticket` is rejected. It is not one of the seventeen tools. The error reason is: `Self-approval is forbidden: agents cannot approve their own tickets via MCP. A person runs corridor approve <ticketId>.`

`corridor approve` marks the ticket approved. It does not perform the click, type, set-value, press, or focus. The default approver recorded by the command is `cli_operator`. `--by` sets another name.

## Walkthrough

1. Snapshot an app and take an element ref from the result. The schema example shape is `@s1:e2`.

2. Call `desktop_click` with that ref and no ticket:

```json
{"ref": "@s1:e2"}
```

3. The MCP call returns a normal tool result (`isError` false). The JSON text inside it has `ok` false and `status` `approval_required`. It includes `ticketId`, `action`, `refId`, `targetDigest`, `expiresAt`, and `instructions`. The instructions string is:

`Run 'corridor approve <ticketId>' to authorize, then retry with approval_ticket.`

A terminal call such as `corridor click @s1:e2` does the same pause and exits `5`.

4. In a terminal, a person runs:

```sh
corridor approve <ticketId>
```

The command prints a JSON envelope with that ticket id and status `approved`. Approval is allowed only from `pending`, and only before `expiresAt`.

5. Retry the same tool with the same arguments plus the ticket. For this click:

```json
{"ref": "@s1:e2", "approval_ticket": "<ticketId>"}
```

The server consumes the ticket and runs the action. A consumed ticket cannot be used again. `consumeTicket` rejects status `consumed` with `ticketAlreadyConsumed`.

`desktop_type`, `desktop_set_value`, and `desktop_press` use the same two-step shape. Their schemas include `approval_ticket`. Retry with the same fields as the first call, plus `approval_ticket`. The server checks that payload against the stored ticket.

`desktop_focus` and `corridor focus <refId>` use the same two-step approval shape. The `desktop_focus` schema publishes `approval_ticket` alongside `ref` and `session_id`, and `corridor focus <refId> --approval-ticket <ticketId>` (or `-t <ticketId>`) resumes the approved focus ticket.

`corridor reject <ticketId>` sets the ticket to `rejected`. The MCP tool `desktop_reject_ticket` does the same. A rejected ticket cannot be consumed.

## Lifetime

A ticket lasts 15 minutes. The store default is `900` seconds. `expiresAt` is `createdAt + 900`. `isExpired` is true when the current time is greater than `expiresAt`. An expired ticket moves to status `expired` when someone approves or consumes it, and that call fails.

Creating a ticket also extends the matching session locator until the ticket’s `expiresAt`, so the ref can still be resolved for the retry. Press targets are synthetic locators and are not stored as element refs.

## Where tickets are stored

Tickets are JSON files under the temporary directory:

`$TMPDIR/laconiq-corridor-<uid>/approvals/ticket-<ticketId>.json`

`<uid>` is the numeric user id of the process. When `TMPDIR` is unset, the directory is under `/tmp`. The ticket id is a UUID. The approvals directory is mode `0700`, owned by that user, and must be a real directory. Each ticket file is mode `0600`.

Session locators used by refs live beside that folder, in `$TMPDIR/laconiq-corridor-<uid>/session-<sessionId>.json`. The default session id is `default`.
