# Invalid params

People read **LaconIQ Corridor**.

The MCP server returns JSON-RPC `-32602` from one guard in `handleToolsCall`. The message text is always:

`Invalid params: Missing required 'name' field in tools/call`

## Where the message is built

`JSONRPCError.invalidParams` in [`Sources/LaconiqCore/Protocol/MCPTypes.swift`](../Sources/LaconiqCore/Protocol/MCPTypes.swift) sets `code` to `-32602` and sets `message` to `Invalid params: ` followed by the detail string. `data` stays nil.

The server calls that function once. `MCPServerEngine.handleToolsCall` in [`Sources/LaconiqCore/Protocol/MCPServerEngine.swift`](../Sources/LaconiqCore/Protocol/MCPServerEngine.swift) passes this detail:

`Missing required 'name' field in tools/call`

Joined, those two pieces are the message above. No other call site passes a detail.

## When that call runs

`corridor mcp` and `corridor --mcp` in [`Sources/laconiq-corridor/main.swift`](../Sources/laconiq-corridor/main.swift) build an `MCPServerEngine` and call `run`. `MCPServer.run` in [`Sources/laconiq-corridor/MCPServer.swift`](../Sources/laconiq-corridor/MCPServer.swift) calls the same `run`.

`run` reads standard input, splits on a line feed (`0x0A`), and drops one trailing carriage return (`0x0D`). An empty line is skipped. Each remaining line goes to `processMessage`. A response from `processMessage` goes to `writeStdoutFrame`.

`handleToolsCall` runs when the line is one JSON object, `jsonrpc` is the string `2.0`, `method` is the string `tools/call`, the object includes an `id` key, and the server state is `initializing` or `initialized`.

`handleInitialize` sets the state to `initializing` before it writes the initialize result. The notification `notifications/initialized` or `initialized` sets the state to `initialized`. The `shutdown` case is never assigned. `run` reads until standard input reaches end of file. Its loop condition is `state != .shutdown`.

The handler reads `params` with `jsonObject["params"] as? [String: Any] ?? [:]`. A missing `params`, and a `params` value that is a string, number, boolean, array, or null, arrive as an empty dictionary.

The guard is `params["name"] as? String`. The cast fails in each of these cases, and each one returns the same `-32602` message:

- The object has no `name` key.
- `name` is JSON null.
- `name` is a number, a boolean, an object, or an array.

A string `name` passes the guard, including the empty string `""`. That request continues in [Missing and empty tool names](missing-name.md). On the failing cast, `canonicalizeToolName`, the tool filter, the audit emitter, and `dispatchToolExecution` stay uncalled. The handler returns at the guard.

A `tools/call` line with no `id` key is a notification. `handleNotification` writes `Absorbed notification: tools/call` on standard error, inside a `[LACONIQ_MCP]` line. `processMessage` returns nil, so standard output gets no frame for that line. The name stays unread.

While the state is `uninitialized`, a `tools/call` that has an `id` returns `-32002` with the message `Server not initialized: 'initialize' must precede tool requests`. The name stays unread. `ping` is accepted in that state. `initialize` reads an optional string `protocolVersion` and returns a result. It does not call `invalidParams`.

`tools/list` uses `-32603` with the message `Internal error: Failed to serialize tools registry` when the tool list cannot be serialized. A tool payload that cannot be serialized uses `-32603` with the message `Internal error: Failed to serialize tool payload`. After a string `name` is accepted, a rejected argument comes back as a tool result. Those string codes are in [Call errors](call-error.md). The integer codes are listed in [Errors](errors.md).

## The bytes on standard output

`encodeResponse` uses `JSONEncoder()` with no `outputFormatting`. `JSONRPCResponse` sets `jsonrpc` to `2.0`, copies the request id, leaves `result` nil, and leaves `error.data` nil. Nil `result` and nil `data` are omitted. `.sortedKeys` stays off, and key order is left to that encoder. The bytes are compact, with no space around `:` or `,`.

| Field | JSON |
| --- | --- |
| `jsonrpc` | the string `2.0` |
| `id` | the id copied by `extractId` |
| `result` | omitted |
| `error.code` | `-32602` |
| `error.message` | `Invalid params: Missing required 'name' field in tools/call` |
| `error.data` | omitted |

For request id `1`, one process can encode:

```json
{"jsonrpc":"2.0","id":1,"error":{"code":-32602,"message":"Invalid params: Missing required 'name' field in tools/call"}}
```

Another process can place `jsonrpc`, `id`, `error`, `code`, and `message` in a different order. The code stays `-32602`. The message stays `Invalid params: Missing required 'name' field in tools/call`.

`writeStdoutFrame` writes those bytes to standard output, then one line feed (`0x0A`). When encoding throws, `encodeResponse` returns nil and `run` writes nothing on standard output for that line.

`extractId` reads the `id` on the same object. A string stays a string. A JSON number becomes a 64-bit integer, and a fraction is dropped, so `1.9` becomes `1` and `-1.9` becomes `-1`. JSON `true` becomes `1` and JSON `false` becomes `0`. JSON null, an object, an array, or any other JSON value becomes JSON null. This error is written only for a request that has an `id` key, so the response includes `id`.
