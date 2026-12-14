# Missing and empty tool names

People read **LaconIQ Corridor**.

`tools/call` carries the tool name in `params.name`. `MCPServerEngine.handleToolsCall` in [`Sources/LaconiqCore/Protocol/MCPServerEngine.swift`](../Sources/LaconiqCore/Protocol/MCPServerEngine.swift) reads that value with `params["name"] as? String`. A value that fails the cast returns a JSON-RPC error. The empty string `""` passes the cast and returns a tool result.

## Before the name is read

`processMessage` runs first.

A line with no `id` key is a notification. `handleNotification` writes `Absorbed notification: tools/call` on standard error, inside a `[LACONIQ_MCP]` diagnostic line. `processMessage` returns nil. `run` writes nothing on standard output. The name stays unread, whether the field is absent or `""`.

A line that has an `id` while the state is `uninitialized` returns JSON-RPC `-32002`. `JSONRPCError.serverNotInitialized` sets the message to `Server not initialized: 'initialize' must precede tool requests`. The name stays unread. `initialize` sets the state to `initializing` before its own result is written, so the next request with an `id` enters `handleToolsCall`.

The sections below are that later request. The state is `initializing` or `initialized`, and the line includes an `id`.

## A missing name

`processMessage` passes `params` through when that value is a JSON object. A missing `params`, and a `params` that is a string, number, boolean, array, or null, arrive as `[:]`.

The cast fails when `name` is absent from that object. It also fails when `name` is JSON null, a number, a boolean, an object, or an array. The message stays `Invalid params: Missing required 'name' field in tools/call` in every one of those cases, including a key that is present and holds a non-string.

`JSONRPCError.invalidParams` builds that error. The code is `-32602`. The detail `Missing required 'name' field in tools/call` is prefixed with `Invalid params: `. `JSONRPCResponse` sets `jsonrpc` to `2.0`, copies the request id, leaves `result` nil, and leaves `error.data` nil.

`canonicalizeToolName`, the tool filter, the audit emitter, and `dispatchToolExecution` stay uncalled. The handler returns at the guard.

`encodeResponse` uses `JSONEncoder()` with no `outputFormatting`. Nil `result` and nil `error.data` are omitted. Key order follows that encoder. The bytes are compact. One encoding is:

```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "error": {
    "code": -32602,
    "message": "Invalid params: Missing required 'name' field in tools/call"
  }
}
```

Another process can place `jsonrpc`, `id`, `error`, `code`, and `message` in a different order. The code stays `-32602`. The message stays `Invalid params: Missing required 'name' field in tools/call`. The object has no `result` field and no `data` field.

`run` passes those bytes to `writeStdoutFrame`. That writes the JSON to standard output, then one line feed (`0x0A`). When encoding throws, `encodeResponse` returns nil and `run` writes nothing on standard output for that line.

`extractId` copies the id. A string stays a string. A JSON number becomes a 64-bit integer, and a fractional number is truncated. JSON `true` becomes `1` and JSON `false` becomes `0`. JSON null, an object, an array, or any other JSON value becomes JSON null.

## An empty name

The string `""` satisfies `as? String`. `canonicalizeToolName` keeps a name that already starts with `desktop_`. Any other name, including `""`, has each `-` replaced with `_` and then gains the prefix `desktop_`. The canonical name of `""` is `desktop_`.

`params.arguments` is read after that. A missing `arguments` value, and an `arguments` value that is not an object, become an empty map. The empty name still selects no switch case.

`corridor mcp` and `corridor --mcp` build the engine in [`Sources/laconiq-corridor/main.swift`](../Sources/laconiq-corridor/main.swift). That launch installs an `AuditEmitter`. `toolFilter` stays nil unless `LACONIQ_MCP_BROKER_CONTEXT` names a broker file.

With no filter, the handler emits `tool.requested` before dispatch. The recorded tool name is `desktop_`. `toolNameToGenericAction` drops the prefix `desktop_`, so the recorded action is `""`. A throw from that write returns a tool result with `isError` true. The payload code is `AUDIT_RECORDING_FAILED`. The message is `Audit logging is unavailable: `, then the thrown error's description, then ` Next: fix the audit directory so this user can write it, then start again. The action was not run.` Dispatch stays uncalled.

When that write succeeds, `dispatchToolExecution` switches on `desktop_`. The `default` case throws `ServiceError.unsupportedOperation` with operation `desktop_` and reason `Tool 'desktop_' is not recognized.`

`ServiceError.code` for that case is `UNSUPPORTED_OPERATION`. `mapServiceError` pairs the code with `localizedDescription`. For this `LocalizedError`, that string is `errorDescription`:

`UNSUPPORTED_OPERATION: Operation 'desktop_' is unsupported: Tool 'desktop_' is not recognized.`

The handler then emits `tool.failed` with code `UNSUPPORTED_OPERATION`. The emit is `try?`, so a throw from that write is discarded. The returned object is the unsupported-operation result.

`encodeToolResult` serializes the payload with sorted keys and stores that JSON in `result.content` as one item. The item's `type` is `text` and its `text` is that JSON string. `result.isError` is true. `encodeDictionaryResponse` writes the envelope with sorted keys: `id`, `jsonrpc`, `result`. The process writes one compact line and a line feed.

For request id `1`:

```json
{
  "id": 1,
  "jsonrpc": "2.0",
  "result": {
    "content": [
      {
        "text": "{\"error\":{\"code\":\"UNSUPPORTED_OPERATION\",\"message\":\"UNSUPPORTED_OPERATION: Operation 'desktop_' is unsupported: Tool 'desktop_' is not recognized.\"},\"error_code\":\"UNSUPPORTED_OPERATION\",\"message\":\"UNSUPPORTED_OPERATION: Operation 'desktop_' is unsupported: Tool 'desktop_' is not recognized.\",\"ok\":false}",
        "type": "text"
      }
    ],
    "isError": true
  }
}
```

The parsed text is:

```json
{
  "error": {
    "code": "UNSUPPORTED_OPERATION",
    "message": "UNSUPPORTED_OPERATION: Operation 'desktop_' is unsupported: Tool 'desktop_' is not recognized."
  },
  "error_code": "UNSUPPORTED_OPERATION",
  "message": "UNSUPPORTED_OPERATION: Operation 'desktop_' is unsupported: Tool 'desktop_' is not recognized.",
  "ok": false
}
```

A name made only of spaces is a string, so it takes this path. `canonicalizeToolName` leaves the spaces in place. `" "` becomes `desktop_ ` with the space kept. The switch misses that string, and the `UNSUPPORTED_OPERATION` message quotes it. Other spellings that miss a case are in [Canonical names](canonical.md).

When `LACONIQ_MCP_BROKER_CONTEXT` is set, `toolFilter` is a `BrokerAllowlistGate`. `evaluateToolCall` receives `desktop_` and runs before dispatch. A denial returns `isError` true and leaves the switch uncalled. Kill switch, call budget, and an allowlist miss are the denials in [Call errors](call-error.md). The allowlist denial quotes the name passed into `evaluateToolCall`, which is `desktop_`:

`Tool 'desktop_' is not in the broker allowlist. Next: add it to the file named by LACONIQ_MCP_BROKER_CONTEXT, or unset that variable and start again. LaconIQ Corridor starts without a broker file.`

An allowlist that contains `desktop_` lets the call continue. The handler emits `tool.requested`, then the switch misses `desktop_` and returns the `UNSUPPORTED_OPERATION` result above.

A tool filter that is not a `BrokerAllowlistGate` uses the same `TOOL_NOT_ALLOWLISTED` result and quotes `params.name` as sent. For `""` that quote is empty. The default `mcp` launch installs either no filter or a `BrokerAllowlistGate`.
