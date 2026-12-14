# List changed

People read **LaconIQ Corridor**.

`capabilities.tools.listChanged` is the boolean `false`. The server sends no list-changed notification.

## The capability

`handleInitialize` in `Sources/LaconiqCore/Protocol/MCPServerEngine.swift` builds this on every `initialize` request:

```json
"capabilities": {
  "tools": {
    "listChanged": false
  }
}
```

`capabilities` has one key, `tools`. `tools` has one key, `listChanged`. `listChanged` is the boolean literal `false`. No other capability is set. The literal is the same on a later `initialize`. It is independent of `ToolRegistry`, the broker filter, and the server state. The rest of the result is in [Initialize](initialize.md).

## Outbound frames

`MCPServerEngine.run` writes standard output only when `processMessage` returns bytes. `writeStdoutFrame` writes those bytes, then a single `0x0A`.

`encodeDictionaryResponse` writes `jsonrpc` `2.0`, the request `id`, and `result`. `encodeResponse` writes a `JSONRPCResponse` from `Sources/LaconiqCore/Protocol/MCPTypes.swift`. A response from that path has `jsonrpc`, `id`, and `error`. Both shapes answer a request. The encoded object has no `method` key.

The source contains no `notifications/tools/list_changed`. `Sources/laconiq-corridor/MCPServer.swift` forwards `run` to this engine and writes no JSON-RPC of its own. `main.swift` starts the same `MCPServerEngine` for `mcp` and `--mcp`.

## Incoming notifications

A message with no `id` key is an incoming notification. `processMessage` calls `handleNotification` and returns nil, so `writeStdoutFrame` does not run.

`notifications/initialized` and `initialized` set the state to `initialized` and write this diagnostic on standard error:

`Received initialized notification. Server is active.`

`notifications/cancelled` and `$/cancelRequest` write this diagnostic on standard error:

`Request cancellation received.`

Every other incoming method writes this diagnostic on standard error, with that method name at the end:

`Absorbed notification: <method>`

An incoming list-changed notification takes that last path. Standard output stays unchanged.

## A later tools/list

`handleToolsList` copies `ToolRegistry.allTools`. With a filter installed, it keeps each tool for which `isToolAllowed` returns true, and returns that array as `result.tools`.

On an `mcp` launch with a broker file, the filter is a `BrokerAllowlistGate` built from the policy loaded at startup. `isToolAllowed` returns false for every name when `KillSwitchController.isEngaged` is true, when that policy's `killSwitchEngaged` is true, or when `callsMade` has reached `perTurnCallBudget`. `isEngaged` checks in-memory state, an optional context check, and the kill-switch file. `evaluateToolCall` adds one to `callsMade` when a `tools/call` is allowed. A later `tools/list` can therefore return a shorter `tools` array, including `"tools": []`.

That later array is the `result` of the new `tools/list` request. `writeStdoutFrame` runs for that response. The client sees the new list by sending `tools/list` again. The filter rules are in [Broker file and tools/list](broker-filter.md).
