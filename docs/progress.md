# Progress

People read **LaconIQ Corridor**.

The MCP server does not emit progress notifications. `MCPServerEngine` never writes `notifications/progress`. It has no progress token, and it does not write to standard output while a tool is still running.

## Result path

A finished `tools/call` uses this path:

`handleToolsCall` → `encodeToolResult` → `encodeDictionaryResponse` → `writeStdoutFrame`

`handleToolsCall` runs `dispatchToolExecution` to completion. On success it returns `encodeToolResult` with `isError` false and the tool payload. `encodeToolResult` serializes that payload as JSON with sorted keys. The JSON-RPC `result` holds:

- `content`: one object whose `type` is `text` and whose `text` is that JSON string
- `isError`: false

`encodeDictionaryResponse` wraps the object as JSON-RPC `2.0` with the request `id` and that `result`. `run` passes the bytes to `writeStdoutFrame`. `writeStdoutFrame` writes them, then a single `0x0A`, to standard output.

A denied call, a failed call, and an audit-write failure return through `encodeToolResult` with `isError` true, then the same `encodeDictionaryResponse` and `writeStdoutFrame` steps.

`initialize`, `ping`, and `tools/list` skip `encodeToolResult`. Each returns through `encodeDictionaryResponse` and `writeStdoutFrame`. A JSON-RPC error returns through `encodeResponse` and `writeStdoutFrame`. `encodeResponse` writes a `JSONRPCResponse` whose `error` is set.

## Requests and incoming notifications

`processMessage` returns bytes only for a request that includes an `id`. The line `writeStdoutFrame` writes is a response. Its keys are `jsonrpc`, `id`, and `result`, or `jsonrpc`, `id`, and `error`.

A line with no `id` is an incoming notification. `handleNotification` absorbs `notifications/initialized`, `initialized`, `notifications/cancelled`, and `$/cancelRequest`. Any other incoming notification is absorbed. `processMessage` returns nothing, so `writeStdoutFrame` does not run.

`initialize` reports one capability: `capabilities.tools.listChanged` is false.

Diagnostics go to standard error as `[LACONIQ_MCP] [<timestamp>] <message>`. The timestamp comes from `ISO8601DateFormatter`. Those lines stay on standard error.
