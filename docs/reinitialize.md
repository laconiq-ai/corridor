# Second initialize

People read **LaconIQ Corridor**.

A second `initialize` request is a later JSON-RPC 2.0 request whose `method` is `initialize` on the same `MCPServerEngine`. `processMessage` in `Sources/LaconiqCore/Protocol/MCPServerEngine.swift` calls `handleInitialize` for it. The handler sets the server state to `initializing` and returns the initialize result.

## Request

The line is one JSON object, `jsonrpc` is the string `2.0`, `method` is the string `initialize`, and the object includes an `id` key. That id may be a string, a number, or null. The response echoes it.

The first `initialize` request has already run `handleInitialize`, which set the state to `initializing`. A later `notifications/initialized` or `initialized` notification sets the state to `initialized`. The second `initialize` request arrives in `initializing` or, after that notification, in `initialized`.

`state` starts as `uninitialized`. The only later assignments in this file are `state = .initializing` inside `handleInitialize` and `state = .initialized` inside `handleNotification`.

While `state` is `uninitialized`, a method other than `initialize` or `ping` returns `-32002` with the message `Server not initialized: 'initialize' must precede tool requests`. On the second request the state is `initializing`, `initialized`, or `shutdown`, so that check lets `initialize` through. The method switch calls `handleInitialize`. Every later `initialize` request calls this same handler.

`run` keeps reading standard input while `state != .shutdown`. The sources name `ServerState.shutdown` and use it in that comparison, and they contain no `state = .shutdown` assignment. If `processMessage` is called with the state already `shutdown`, the `initialize` case still calls `handleInitialize`.

## Return value

`handleInitialize` builds a new result from the second request. It reads `params.protocolVersion` when that value is a string. A missing `params` object, a `params` value that is not an object, or a `protocolVersion` that is not a string, counts as no requested version. Any other param is ignored. The first request's negotiated version is left unread.

The handler keeps the supported versions `2025-06-18` and `2024-11-05`, and chooses `protocolVersion` in this order:

| This request's `protocolVersion` | Returned `protocolVersion` |
| --- | --- |
| a string in that list | that string |
| any other string that is greater than or equal to `2025-06-18` | `2025-06-18` |
| omitted, not a string, or any remaining string | `2024-11-05` |

The comparison is Swift `String` order (`>=`). It compares code points.

`encodeDictionaryResponse` returns one JSON object. Keys are sorted at every level. `JSONSerialization` escapes each `/` in a string as `\/`. `run` passes that object to `writeStdoutFrame`, which writes the bytes and then a line feed (`0x0A`). The object has three keys:

| Key | Value |
| --- | --- |
| `jsonrpc` | `2.0` |
| `id` | the request id |
| `result` | the four fields below |

`result` has four fields:

| Field | Value |
| --- | --- |
| `protocolVersion` | the string chosen above |
| `capabilities` | one key, `tools`, whose only key `listChanged` is the boolean `false` |
| `serverInfo.name` | `CorridorIdentity.packageId`, the string `laconiq-corridor` |
| `serverInfo.version` | `CorridorIdentity.version`, the string `1.3.2` |
| `instructions` | the string below |

`serverInfo` and `instructions` come from `Sources/LaconiqCore/CorridorIdentity.swift`. `instructions` is filled from `handshake`, `displayName`, `command`, and `page`. `handshake` is `laconiq-corridor 1.3.2`. `displayName` is LaconIQ Corridor. `command` is `corridor`. `page` is `https://corridor.laconiq.ai`.

The `instructions` value, before slash escaping, is:

`Handshake: laconiq-corridor 1.3.2. LaconIQ Corridor is a free local Mac accessibility MCP server. The command is corridor. Page: https://corridor.laconiq.ai. It starts with no account and no broker file. Typing is enabled. Use desktop_snapshot to capture element references (@ref IDs), and interact using desktop_click, desktop_type, desktop_set_value, desktop_press, or desktop_focus. Mutating actions require a human approval ticket. A person runs corridor approve <ticketId>, then the caller retries with approval_ticket. MCP tools cannot approve tickets; a person approves in the Permissions Dashboard or with corridor approve. Any program with shell access as this Mac user can do what that user can, so do not give agents unsupervised shell access if approvals matter. Destructive shortcuts stay blocked.`

The example below is a second request. Its id is `2` and its `protocolVersion` is `2024-11-05`, so the returned `protocolVersion` is `2024-11-05`. The example is broken across lines so it can be read. The process writes the same object on one line. The first request's result is described in [Initialize](initialize.md).

```json
{
  "id": 2,
  "jsonrpc": "2.0",
  "result": {
    "capabilities": {
      "tools": {
        "listChanged": false
      }
    },
    "instructions": "Handshake: laconiq-corridor 1.3.2. LaconIQ Corridor is a free local Mac accessibility MCP server. The command is corridor. Page: https:\/\/corridor.laconiq.ai. It starts with no account and no broker file. Typing is enabled. Use desktop_snapshot to capture element references (@ref IDs), and interact using desktop_click, desktop_type, desktop_set_value, desktop_press, or desktop_focus. Mutating actions require a human approval ticket. A person runs corridor approve <ticketId>, then the caller retries with approval_ticket. MCP tools cannot approve tickets; a person approves in the Permissions Dashboard or with corridor approve. Any program with shell access as this Mac user can do what that user can, so do not give agents unsupervised shell access if approvals matter. Destructive shortcuts stay blocked.",
    "protocolVersion": "2024-11-05",
    "serverInfo": {
      "name": "laconiq-corridor",
      "version": "1.3.2"
    }
  }
}
```

## State it sets

`handleInitialize` takes `lock`, assigns `state = .initializing`, and releases `lock` before it builds the result. The result has no state field.

| State when the second request arrives | State after the handler returns |
| --- | --- |
| `initializing` | `initializing` |
| `initialized` | `initializing` |
| `shutdown` | `initializing` |

The next request is handled on the `initializing` row in [Server state](state.md). That row accepts `initialize`, `ping`, `tools/list`, and `tools/call`.

## Line with no id

A line whose method is `initialize` and which has no `id` key is a notification. `handleNotification` writes `Absorbed notification: initialize` on standard error through `logDiagnostic`, and the state stays at the value that line found. `processMessage` returns nil, so `writeStdoutFrame` writes nothing on standard output. The diagnostic line has the form `[LACONIQ_MCP] [<timestamp>] Absorbed notification: initialize`. The timestamp comes from `ISO8601DateFormatter`.
