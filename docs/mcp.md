# MCP

LaconIQ Corridor starts its MCP server with the `mcp` subcommand. The process reads newline-delimited JSON-RPC 2.0 on standard input and writes one JSON object per line on standard output. The handshake name is `laconiq-corridor`. The handshake version is `1.3.2`.

## Launch

```sh
laconiq-corridor mcp
corridor mcp
laconiq-corridor --mcp
corridor --mcp
```

`main.swift` starts `MCPServerEngine` when the first argument is `mcp`, or when `--mcp` appears anywhere in the arguments. The executable name is `laconiq-corridor`. The command is `corridor`.

That launch sets `allowPhysicalKeyboard` to true, so typing is on. It sets `requireApprovalForMutations` to true. It starts with no account and no broker file. Claude Desktop, Codex, and Cursor use this command in [Clients](clients.md). The seventeen tools are in [MCP tools](tools.md).

`--mock` on a launch that starts the engine selects `MockAccessibilityDriver`. `corridor mcp --mock` and `corridor --mcp --mock` both do that.

`CLIRunner` owns a launch whose first token is a flag and whose verb is `mcp`. `corridor --session work mcp` and `corridor --mock mcp` take that path. Standard error receives this line, and the process exits `0`:

`[INFO] Launching MCP stdio server mode. Typing is on. Handshake: laconiq-corridor 1.3.2`

`MCPServerEngine` stays unstarted on that path. Arguments after a real `mcp` launch are not a session selector. Each tool call carries its own `session_id`. Where a schema gives a default, that default is `default`.

Help prints the handshake on the `mcp` line: `Launch the MCP server. Typing is on. Handshake: laconiq-corridor 1.3.2`.

## Startup failures

`LACONIQ_MCP_BROKER_CONTEXT` is optional. When it is unset or empty, the server starts with the full tool registry and no broker file. When it is set and the file cannot be loaded, standard error receives `[LACONIQ_BROKER_FATAL]` and the process exits `1` before the engine reads standard input.

Audit logging starts before the engine. When that start fails, standard error receives `[LACONIQ_FATAL] Audit logging could not start:` and the process exits `1`. When `DesktopService` cannot be built, standard error receives `[LACONIQ_FATAL] Desktop service could not start:` and the process exits `1`.

## Standard input

`MCPServerEngine.run` reads `FileHandle.standardInput` until a read returns empty. An empty read is end of input. Bytes stay in a buffer, and each `0x0A` ends one message. A trailing `0x0D` on that line is removed. An empty line is skipped. One read may hold several lines.

A message is one JSON object. `jsonrpc` must be the string `2.0`, and `method` must be a string. A successful response is that object encoded with sorted keys, then a single `0x0A`, on standard output. Error responses are `JSONRPCResponse` values from `JSONEncoder`, followed by the same newline.

A message with no `id` key is a notification. `processMessage` returns nothing, so standard output gains no line. An `id` of null is still a request. `id` may be a string, a number, or null, and the response echoes it.

Diagnostics go to standard error:

`[LACONIQ_MCP] [<timestamp>] <message>`

The timestamp comes from `ISO8601DateFormatter`. The first diagnostic is `Starting MCPServerEngine on standard input/output...`. End of input logs `Standard input EOF reached. Exiting engine loop.` `main.swift` then exits `0`.

## Handshake

The opening request is `initialize`. In the result, `serverInfo.name` is `laconiq-corridor` and `serverInfo.version` is `1.3.2`. Those values are `CorridorIdentity.packageId` and `CorridorIdentity.version`. The handshake string is `laconiq-corridor 1.3.2`, which is `CorridorIdentity.handshake`.

```json
{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}
```

The result fields are `protocolVersion`, `capabilities`, `serverInfo`, and `instructions`.

```json
{
  "protocolVersion": "2025-06-18",
  "capabilities": {
    "tools": {
      "listChanged": false
    }
  },
  "serverInfo": {
    "name": "laconiq-corridor",
    "version": "1.3.2"
  }
}
```

`capabilities.tools.listChanged` is false.

The supported protocol versions are `2025-06-18` and `2024-11-05`. A requested version in that list is returned unchanged. Any other requested string that compares greater than or equal to `2025-06-18` is answered as `2025-06-18`. A missing `protocolVersion`, or any other string, is answered as `2024-11-05`. The comparison is Swift string order.

`instructions` begins `Handshake: laconiq-corridor 1.3.2.` It names the display name, the command `corridor`, and the page https://corridor.laconiq.ai. It also says the launch has no account and no broker file, and that typing is enabled.

`initialize` sets the server state to `initializing`. `tools/list` and `tools/call` are accepted in that state. The client then sends `notifications/initialized` or `initialized`. Either notification sets the state to `initialized` and writes `Received initialized notification. Server is active.` on standard error. Those notifications produce no standard output line.

Before `initialize`, `ping` is accepted and returns an empty result object. Any other request in the `uninitialized` state returns JSON-RPC error `-32002` with the message `Server not initialized: 'initialize' must precede tool requests`.

## Methods

The engine answers four methods.

`ping` returns `{}`.

`tools/list` returns `tools` from `ToolRegistry.allTools`. With a loaded broker file, the list is the tools that filter allows. Names, descriptions, and arguments are in [MCP tools](tools.md).

`tools/call` reads `params.name` and `params.arguments`. A missing `name` is JSON-RPC error `-32602`, message `Invalid params: Missing required 'name' field in tools/call`. A name that already starts with `desktop_` is kept. Any other name is prefixed with `desktop_`, and each `-` in that name becomes `_`. A missing `arguments` object is treated as empty.

A tool result is a JSON-RPC result whose `content` array holds one text item, plus `isError`:

```json
{
  "content": [
    {
      "type": "text",
      "text": "{...}"
    }
  ],
  "isError": false
}
```

`text` is the tool payload as JSON with sorted keys. A denied or failed tool call uses the same shape with `isError` true.

Any other method returns `-32601`, message `Method not found: '<method>'`.

A line that is not JSON returns `-32700`, message `Parse error: Invalid JSON`. An object whose `jsonrpc` is not `2.0`, or that has no string `method`, returns `-32600`, message `Invalid Request: Malformed JSON-RPC 2.0 envelope`.

`notifications/cancelled` and `$/cancelRequest` are absorbed. The cancellation diagnostic is `Request cancellation received.` Any other notification is absorbed, and the diagnostic is `Absorbed notification: <method>`.

## Where approval lives

Click, type, set-value, press, and focus on this launch still wait for a person to approve a ticket. The ticket steps live in [Approval](approval.md). Destructive shortcuts stay blocked. The list is in [Guardrails](guardrails.md).
