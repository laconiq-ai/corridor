# Session

In LaconIQ Corridor, an approval retry stays in the MCP process that issued the ticket.

`corridor mcp` and `--mcp` are that process. The executable builds one `DesktopService` with approval required, builds one `MCPServerEngine` around it, and calls `run()`. `run()` reads newline-delimited JSON-RPC from standard input. Each line is `processMessage` on that engine. The loop keeps reading until standard input ends or the server state is `shutdown`.

Click, type, set-value, press, and focus, called with no `approval_ticket`, return `approval_required` and a ticket id. The engine writes that response, and the same loop waits for the next line.

A person approves in a terminal with `corridor approve <ticketId>`. That command takes the CLI path, a separate process. The MCP server rejects `desktop_approve_ticket`. MCP tools cannot approve tickets. A person runs `corridor approve <ticketId>`, then retries with `approval_ticket`.

The retry is the same tool on that same standard input, with `approval_ticket` set to the id from the first call. `MCPServerEngine` calls `executeTicket` on the `DesktopService` from launch. `executeTicket` consumes the ticket and performs the action in that process.

`createApprovalTicket` calls `extendLocatorLifetime` so the session locator lasts until the ticket `expiresAt`. That call is there so this process can retry after the CLI approve. `extendLocatorLifetime` records the same purpose: a person approves, and the same process retries. A press target is a synthetic locator stored on the ticket. The press retry still goes through `executeTicket` in this process.
