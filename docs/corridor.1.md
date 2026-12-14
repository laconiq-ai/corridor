# corridor(1)

## Name

corridor — free local Mac accessibility tool and MCP server

## Synopsis

```
corridor
corridor --help
corridor -h
corridor help
corridor mcp
corridor --mcp
corridor version
corridor --version
corridor -v
corridor doctor
corridor approve <ticketId>
corridor approve <ticketId> --by <name>
corridor approve <ticketId> -b <name>
```

## Description

People read LaconIQ Corridor. It is a free local Mac accessibility tool and an MCP server. The command is `corridor`. Computers read `laconiq-corridor`. That string is the package name, the executable name, and the MCP server name. The app id is `com.laconiq.corridor`. The page is https://corridor.laconiq.ai. The handshake is `laconiq-corridor 1.3.1`.

`corridor` with no arguments prints the help text on standard error and exits 2. `corridor --help`, `corridor -h`, and `corridor help` print that same text and exit 0. Standard output stays empty.

The help text begins:

```
laconiq-corridor 1.3.1
LaconIQ Corridor — free local Mac accessibility tool and MCP server

Package: laconiq-corridor
Command: corridor
App id: com.laconiq.corridor
Page: https://corridor.laconiq.ai
```

It then states that `mcp` starts with no account and no broker file. Typing is on for that launch. Click, type, set-value, press, and focus still require a human approval ticket. MCP tools cannot approve tickets. A person approves in the dashboard or with `corridor approve`. Any program with shell access as this Mac user can do what that user can, so do not give agents unsupervised shell access if approvals matter. Destructive shortcuts stay blocked. `LACONIQ_MCP_BROKER_CONTEXT` is optional. If it is set and the file is invalid, startup fails. Tickets and element locators stay valid for 15 minutes.

Usage is `corridor <command> [options]`.

An unknown command such as `corridor nosuch` exits 2. Standard error is:

```
[ERROR] Unknown command: 'nosuch'. Run with --help for usage.
```

Standard output is a JSON object with `"ok" : false`, `"code" : "INVALID_ARGUMENTS"`, and that same sentence in `"message"`.

`corridor --help` also lists status, permissions, list-apps, list-windows, snapshot, click, type, set-value, press, focus, reject, ticket, diff, find, verify, takeover, release-takeover, and session-status. Global options printed there include `--mock`, `--mcp`, `--enable-keyboard`, `--allow-physical-keyboard`, `-k`, `--session <id>`, `-s <id>`, `--format json`, `--help`, `-h`, `--version`, and `-v`.

## mcp

`corridor mcp` and `corridor --mcp` launch a JSON-RPC 2.0 server. The client writes one JSON object per line on standard input. The server writes one JSON object per line on standard output. Diagnostics go to standard error.

Startup prints a UTC timestamp:

```
[LACONIQ_MCP] [2026-11-30T17:25:55Z] Starting MCPServerEngine on standard input/output...
```

When standard input reaches EOF, the process prints `Standard input EOF reached. Exiting engine loop.` on that same log line and exits 0.

`initialize` returns `protocolVersion`, `capabilities`, `serverInfo`, and `instructions`.

| Client `protocolVersion` | Server `protocolVersion` |
| --- | --- |
| `2024-11-05` | `2024-11-05` |
| `2024-10-07` | `2024-11-05` |
| `2025-06-18` | `2025-06-18` |
| `2025-11-25` | `2025-06-18` |

`capabilities` is `{"tools":{"listChanged":false}}`. `serverInfo.name` is `laconiq-corridor`. `serverInfo.version` is `1.3.1`.

The instructions string is:

```
Handshake: laconiq-corridor 1.3.1. LaconIQ Corridor is a free local Mac accessibility MCP server. The command is corridor. Page: https://corridor.laconiq.ai. It starts with no account and no broker file. Typing is enabled. Use desktop_snapshot to capture element references (@ref IDs), and interact using desktop_click, desktop_type, desktop_set_value, desktop_press, or desktop_focus. Mutating actions require a human approval ticket. A person runs corridor approve <ticketId>, then the caller retries with approval_ticket. MCP tools cannot approve tickets; a person approves in the Permissions Dashboard or with corridor approve. Any program with shell access as this Mac user can do what that user can, so do not give agents unsupervised shell access if approvals matter. Destructive shortcuts stay blocked.
```

After the `notifications/initialized` notification, `tools/list` returns these 17 names:

- `desktop_status`
- `desktop_permissions`
- `desktop_list_apps`
- `desktop_list_windows`
- `desktop_snapshot`
- `desktop_click`
- `desktop_type`
- `desktop_set_value`
- `desktop_press`
- `desktop_focus`
- `desktop_reject_ticket`
- `desktop_get_ticket`
- `desktop_diff_snapshots`
- `desktop_find_elements`
- `desktop_verify_state`
- `desktop_session_status`
- `desktop_human_takeover`

Leave `LACONIQ_MCP_BROKER_CONTEXT` unset to start with no broker file. A set value that does not name a valid file makes `corridor mcp` exit 1 before it serves requests. Standard error then starts with `[LACONIQ_BROKER_FATAL] [mcp_broker_unavailable]`.

A missing file, with `<path>` standing for the value of `LACONIQ_MCP_BROKER_CONTEXT`:

```
[LACONIQ_BROKER_FATAL] [mcp_broker_unavailable] Broker unavailable: Context file not found or inaccessible at '<path>' (errno: 2). Next: fix the file named by LACONIQ_MCP_BROKER_CONTEXT so this user owns it and its mode is 0600, or unset LACONIQ_MCP_BROKER_CONTEXT. LaconIQ Corridor starts without a broker file. An invalid file stops startup.
```

A file whose mode is `0644`:

```
[LACONIQ_BROKER_FATAL] [mcp_broker_unavailable] Broker unavailable: Insecure context file permissions: 0o0644 (strictly requires 0o0600 / S_IRUSR | S_IWUSR). Next: fix the file named by LACONIQ_MCP_BROKER_CONTEXT so this user owns it and its mode is 0600, or unset LACONIQ_MCP_BROKER_CONTEXT. LaconIQ Corridor starts without a broker file. An invalid file stops startup.
```

A mode `0600` file that is not a JSON object:

```
[LACONIQ_BROKER_FATAL] [mcp_broker_unavailable] Broker unavailable: Context file does not contain a valid JSON object. Next: fix the file named by LACONIQ_MCP_BROKER_CONTEXT so this user owns it and its mode is 0600, or unset LACONIQ_MCP_BROKER_CONTEXT. LaconIQ Corridor starts without a broker file. An invalid file stops startup.
```

## version

`corridor version`, `corridor --version`, and `corridor -v` print this JSON on standard output and exit 0. Standard error is empty.

```json
{
  "command" : "version",
  "data" : {
    "app_id" : "com.laconiq.corridor",
    "command" : "corridor",
    "handshake" : "laconiq-corridor 1.3.1",
    "name" : "LaconIQ Corridor",
    "package" : "laconiq-corridor",
    "page" : "https:\/\/corridor.laconiq.ai",
    "version" : "1.3.1"
  },
  "ok" : true
}
```

`data.handshake` is the package id and the version, `laconiq-corridor 1.3.1`. `data.version` is `1.3.1`. `data.name` is the display name. The help line for `--version` is `Print version and handshake (laconiq-corridor 1.3.1)`.

## doctor

`corridor doctor` reports the resolved path of this executable and Accessibility trust.

When Accessibility trust is granted, standard error is:

```
[INFO] Accessibility trust: granted
```

Standard output is:

```json
{
  "command" : "doctor",
  "data" : {
    "accessibility" : "granted",
    "binaryPath" : "/absolute/path/to/laconiq-corridor",
    "isTrusted" : true
  },
  "ok" : true
}
```

The process exits 0. `data.accessibility` is the string `granted`. `data.isTrusted` is the boolean `true`. `data.binaryPath` is the real path of the running executable, with symlinks resolved. The command escapes each `/` in that JSON as `\/`, the same way `version` escapes the page URL. The path above is the field’s shape, not a literal install location.

The help text assigns exit status 4 to missing Accessibility permission.

## approve

A person runs `corridor approve`. The help line is `Approve a pending ticket. A person runs this`.

The ticket id is the first word that does not start with `-`. Put it before any flag:

```
corridor approve <ticketId>
corridor approve <ticketId> --by <name>
corridor approve <ticketId> -b <name>
```

`corridor approve --by <name> <ticketId>` treats `<name>` as the ticket id.

On success the command exits 0, writes nothing to standard error, and prints:

```json
{
  "command" : "approve",
  "data" : {
    "status" : "approved",
    "ticketId" : "<ticketId>"
  },
  "ok" : true
}
```

That envelope does not include the approver. The ticket file records `approvedBy`. With no `--by` or `-b`, the recorded name is `cli_operator`. `--by Ada` records `Ada`. `-b Bea` records `Bea`. The command sets the ticket status to `approved`. It does not print a click, type, set-value, press, or focus result.

The server instructions say what happens next: a person runs `corridor approve <ticketId>`, then the caller retries the same action with `approval_ticket`.

Tickets and element locators stay valid for 15 minutes. This command reads and updates `$TMPDIR/laconiq-corridor-<uid>/approvals/ticket-<ticketId>.json`. `<uid>` is the numeric user id of the process.

With no ticket id, `corridor approve` exits 2. Standard error:

```
[ERROR] Missing required argument: <ticketId>
```

Standard output has `"ok" : false`, `"code" : "INVALID_ARGUMENTS"`, `"exit_code" : 2`, and that same sentence in `"message"`.

An unknown id exits 3. Standard error is `[ERROR] ServiceError TICKET_NOT_FOUND`. Standard output `"message"` is:

```
TICKET_NOT_FOUND: Approval ticket '<ticketId>' was not found. Next: check the id. If it expired, run the action again.
```

Approving a ticket that is already `approved` exits 2. Standard error is `[ERROR] ServiceError INVALID_STATUS_TRANSITION`. Standard output `"message"` is:

```
INVALID_STATUS_TRANSITION: Cannot move ticket '<ticketId>' from 'approved' to 'approved'. Next: run corridor ticket <ticketId> and follow the status it shows.
```

## Exit status

The help text documents these codes:

| Code | Meaning |
| --- | --- |
| 0 | Success (action confirmed or data retrieved) |
| 1 | Internal error, execution failure, or replay rejection |
| 2 | Invalid arguments, usage error, or syntax error |
| 3 | Target element, window, app, or ticket not found |
| 4 | Missing OS permissions (Accessibility permission not granted) |
| 5 | Approval required (action paused pending human approval) |

Observed for the commands on this page:

| Invocation | Exit |
| --- | --- |
| `corridor` with no arguments | 2 |
| `corridor --help`, `corridor -h`, `corridor help` | 0 |
| `corridor version`, `corridor --version`, `corridor -v` | 0 |
| `corridor doctor` when Accessibility trust is granted | 0 |
| `corridor mcp` and `corridor --mcp` after stdin EOF | 0 |
| `corridor mcp` with an invalid `LACONIQ_MCP_BROKER_CONTEXT` file | 1 |
| `corridor approve <ticketId>` for a pending ticket | 0 |
| `corridor approve` with no ticket id | 2 |
| `corridor approve` for an unknown id | 3 |
| `corridor approve` for a ticket already `approved` | 2 |
| `corridor` with an unknown command | 2 |

## See also

https://corridor.laconiq.ai
