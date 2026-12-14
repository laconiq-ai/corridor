# Server state

People read **LaconIQ Corridor**.

The MCP server stores `ServerState` on `MCPServerEngine` in `Sources/LaconiqCore/Protocol/MCPServerEngine.swift`. The cases are `uninitialized`, `initializing`, `initialized`, and `shutdown`. A new engine starts at `uninitialized`.

`run` reads standard input while `state != .shutdown`. Each read that returns bytes is split on a line feed (`0x0A`). A trailing carriage return (`0x0D`) on a line is removed. An empty line is skipped. Each remaining line goes to `processMessage`. A non-nil return is written to standard output by `writeStdoutFrame`.

## What a request is

`processMessage` takes a request when the line is one JSON object, `jsonrpc` is the string `2.0`, `method` is a string, and the object includes an `id` key. That id may be a string, a number, or null. The response echoes it.

A line with no `id` key is a notification. `handleNotification` runs before the state check. Those lines are listed under [Notifications](#notifications).

A body that is not a JSON object returns `-32700` with the message `Parse error: Invalid JSON` and id null. An object whose `jsonrpc` is not the string `2.0`, or whose `method` is not a string, returns `-32600` with the message `Invalid Request: Malformed JSON-RPC 2.0 envelope`. Both replies are built before the state is read. The state stays as it was.

The codes and messages are `JSONRPCError` in `Sources/LaconiqCore/Protocol/MCPTypes.swift`.

## Requests each state accepts

Accepted means `processMessage` calls that method's handler. The handler can still return an error of its own. `tools/call` returns `-32602` with the message `Invalid params: Missing required 'name' field in tools/call` when `name` is not a string. That reply comes from `handleToolsCall`, after the state has accepted `tools/call`.

While the state is `uninitialized`, a method other than `initialize` or `ping` returns `-32002` with the message `Server not initialized: 'initialize' must precede tool requests`.

`initializing`, `initialized`, and `shutdown` pass that check. The switch then accepts four methods:

| Method | Handler |
| --- | --- |
| `initialize` | `handleInitialize` |
| `ping` | `handlePing` |
| `tools/list` | `handleToolsList` |
| `tools/call` | `handleToolsCall` |

Every other method string returns `-32601` with the message `Method not found: '<method>'`. The requested method is placed between the quotes.

| State | `initialize` | `ping` | `tools/list` | `tools/call` | any other method |
| --- | --- | --- | --- | --- | --- |
| `uninitialized` | accepted | accepted | `-32002` | `-32002` | `-32002` |
| `initializing` | accepted | accepted | accepted | accepted | `-32601` |
| `initialized` | accepted | accepted | accepted | accepted | `-32601` |
| `shutdown` | accepted by `processMessage` | accepted by `processMessage` | accepted by `processMessage` | accepted by `processMessage` | `-32601` from `processMessage` |

### uninitialized

`initialize` and `ping` are accepted.

`handleInitialize` sets the state to `initializing` before it builds the result. The response is the initialize result, described in [Initialize](initialize.md). The next request sees `initializing`.

`handlePing` returns an empty result object. The state stays `uninitialized`.

`tools/list`, `tools/call`, and every other method return `-32002`. The state stays `uninitialized`, and those handlers stay uncalled. A request whose method is `notifications/initialized`, `initialized`, `notifications/cancelled`, or `$/cancelRequest` returns `-32002` here. `handleNotification` runs for those method strings when the line has no `id` key.

### initializing

`initialize`, `ping`, `tools/list`, and `tools/call` are accepted.

`handleInitialize` sets the state to `initializing` and returns the initialize result.

`handlePing` returns an empty result object. The state stays `initializing`.

`handleToolsList` and `handleToolsCall` run and leave the state at `initializing`.

Any other method returns `-32601`. The state stays `initializing`.

### initialized

`initialize`, `ping`, `tools/list`, and `tools/call` are accepted.

`handleInitialize` sets the state to `initializing` and returns the initialize result. The following request sees `initializing`.

`handlePing` returns an empty result object. The state stays `initialized`.

`handleToolsList` and `handleToolsCall` run and leave the state at `initialized`.

Any other method returns `-32601`. The state stays `initialized`. A request whose method is `notifications/initialized` or `initialized` returns `-32601` and leaves the state at `initialized`.

### shutdown

`ServerState.shutdown` is the remaining case. `run` continues while `state != .shutdown`. The Swift sources contain that case and that comparison, and they contain no `state = .shutdown` assignment.

An empty read logs `Standard input EOF reached. Exiting engine loop.` and `run` returns. That empty read is how the loop ends.

When `processMessage` is called with the state already `shutdown`, the uninitialized check passes and the same four methods reach their handlers. Any other method returns `-32601`. `handleInitialize` sets the state to `initializing`. `handlePing`, `handleToolsList`, `handleToolsCall`, and the `-32601` path leave the state at `shutdown`.

## Notifications

A notification is a JSON-RPC 2.0 line with a string `method` and no `id` key. `handleNotification` leaves `state` unread. `processMessage` returns nil, and `writeStdoutFrame` stays uncalled for that line. `params` is passed in and left unread.

| Method | State afterward | Standard error text |
| --- | --- | --- |
| `notifications/initialized`, `initialized` | `initialized` | `Received initialized notification. Server is active.` |
| `notifications/cancelled`, `$/cancelRequest` | unchanged | `Request cancellation received.` |
| every other method, including `initialize`, `ping`, `tools/list`, and `tools/call` | unchanged | `Absorbed notification: <method>` |

`logDiagnostic` writes the standard error text as one line:

`[LACONIQ_MCP] [<timestamp>] <text>`

The timestamp comes from `ISO8601DateFormatter`.

`notifications/initialized` and `initialized` set the state to `initialized` from `uninitialized`, from `initializing`, from `initialized`, and from `shutdown`. The next request is then accepted on the `initialized` row. A notification whose method is `initialize` is absorbed, and the state stays where it was.
