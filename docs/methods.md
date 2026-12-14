# MCP methods

People read **LaconIQ Corridor**.

LaconIQ Corridor dispatches MCP methods in `MCPServerEngine.processMessage` (`Sources/LaconiqCore/Protocol/MCPServerEngine.swift`). A JSON object whose `jsonrpc` is the string `2.0` and whose `method` is a string reaches that dispatch. A missing `id` key is a notification and goes to `handleNotification`. Any present `id`, including null, is a request and goes to the request switch. The response echoes that `id`.

Error codes and messages below are `JSONRPCError` in `Sources/LaconiqCore/Protocol/MCPTypes.swift`.

## Requests the server handles

The request switch names four methods.

`initialize` calls `handleInitialize`. Each such request sets the server state to `initializing`. The result carries `protocolVersion`, `capabilities`, `serverInfo`, and `instructions`. `capabilities.tools.listChanged` is false. `serverInfo.name` is the package id `laconiq-corridor`, and `serverInfo.version` is `CorridorIdentity.version`. The method is accepted while the state is `uninitialized`, and the same case handles it again in later states.

`ping` calls `handlePing`. The result is an empty object. The method is accepted while the state is `uninitialized`, and the same case handles it in later states.

`tools/list` calls `handleToolsList`. The result field `tools` is `ToolRegistry.allTools`. With a tool filter installed, the list is the tools that filter allows. Names and arguments are in [MCP tools](tools.md).

`tools/call` calls `handleToolsCall`. It reads `params.name` and `params.arguments`. A missing `name` returns JSON-RPC `-32602` with the message `Invalid params: Missing required 'name' field in tools/call`. A missing `arguments` object is an empty argument map.

`tools/list` and `tools/call` run once the state has left `uninitialized`. `initialize` does that by setting `initializing`. The notifications `notifications/initialized` and `initialized` later set `initialized`. Both of those states take the request switch, so both methods are handled there.

## Requests the server rejects

While the state is `uninitialized`, a request whose method is other than `initialize` or `ping` returns JSON-RPC `-32002` with the message `Server not initialized: 'initialize' must precede tool requests`. That check runs before the switch. In that state, `tools/list`, `tools/call`, and every other method string receive this error.

Once the state is `initializing` or `initialized`, the switch default returns JSON-RPC `-32601` with the message `Method not found: '<method>'`. The requested method is placed between the quotes. The switch names no further request methods, so every method string outside `initialize`, `ping`, `tools/list`, and `tools/call` takes this error.

A request whose method is `notifications/initialized`, `initialized`, `notifications/cancelled`, or `$/cancelRequest` follows those same request rules. Those four strings are handled only when the message has no `id` key.

## Notifications the server handles

`handleNotification` writes no standard output. `processMessage` returns nil, so the client receives no JSON-RPC result and no JSON-RPC error.

`notifications/initialized` and `initialized` set the state to `initialized` and write this diagnostic on standard error:

`Received initialized notification. Server is active.`

`notifications/cancelled` and `$/cancelRequest` write this diagnostic on standard error:

`Request cancellation received.`

Every other notification method writes this diagnostic on standard error, with that method name at the end:

`Absorbed notification: <method>`

## Envelopes that stop before a method

A body that is not a JSON object returns JSON-RPC `-32700` with the message `Parse error: Invalid JSON` and `id` null.

An object whose `jsonrpc` is not the string `2.0`, or whose `method` is not a string, returns JSON-RPC `-32600` with the message `Invalid Request: Malformed JSON-RPC 2.0 envelope`.
