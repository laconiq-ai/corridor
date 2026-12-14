# Stdout frames

A finished `tools/call` on LaconIQ Corridor is one newline-delimited JSON-RPC 2.0 result on standard output. `handleToolsCall` returns the bytes from `encodeToolResult`. `run` passes those bytes to `writeStdoutFrame`, which writes them and then a single line feed (`0x0A`).

## The call that reaches the encoder

`laconiq-corridor mcp` and `laconiq-corridor --mcp` build `MCPServerEngine` in `main.swift` and call `run()`. `corridor mcp` and `corridor --mcp` are that same executable. The output handle is standard output. `handleToolsCall`, `encodeToolResult`, and `writeStdoutFrame` are in `Sources/LaconiqCore/Protocol/MCPServerEngine.swift`.

`run` reads standard input and splits the buffer on `0x0A`. A trailing `0x0D` is removed. Each remaining line goes to `processMessage`. When that returns data, `run` calls `writeStdoutFrame`. For method `tools/call`, after the server has left `uninitialized`, `processMessage` calls `handleToolsCall(id:params:)`. `params` is used when it is an object. A missing `params`, or a `params` that is not an object, arrives as an empty object. The `Data` from that call is the argument to `writeStdoutFrame`.

In `uninitialized`, `processMessage` returns JSON-RPC error `-32002`, message `Server not initialized: 'initialize' must precede tool requests`. `handleToolsCall` stays uncalled. `initialize` sets the state to `initializing` before its own result is written, so the next `tools/call` enters `handleToolsCall`. A message with no `id` key is a notification. `processMessage` returns nil, and `run` writes no frame. An `id` of null is a request. The result echoes null.

## handleToolsCall

`params.name` has to be a string. When it is missing, the return is `encodeResponse` with error `-32602` and message `Invalid params: Missing required 'name' field in tools/call`. `encodeToolResult` stays unused. `run` still frames that error with `writeStdoutFrame`.

A name that already starts with `desktop_` is kept. Any other name is prefixed with `desktop_`, and each `-` becomes `_`. `arguments` is used when it is an object. Any other value, including a missing field, is an empty argument object.

The finishes below return `encodeToolResult`. `isError` is false only when dispatch returned a payload and, if an audit emitter is installed, the `tool.completed` write succeeded.

`BrokerAllowlistGate.evaluateToolCall` can deny the canonical name. `isError` is true. The payload is `ok` false, `error` with that denial's `code` and `message`, plus `error_code` and `message`. Another tool filter uses the same shape with code `TOOL_NOT_ALLOWLISTED`. Its message is `Tool '<name>' is not in the broker allowlist. Next: add it to the file named by LACONIQ_MCP_BROKER_CONTEXT, or unset that variable and start again. LaconIQ Corridor starts without a broker file.` The `<name>` is the original `params.name`. On a launch with no broker file, `toolFilter` is nil and this check is skipped. A failed audit write on these denials is discarded. The denial frame is still returned.

With an `AuditEmitter`, `tool.requested` is written before the tool runs. If that write throws, the return is `encodeToolResult` with `isError` true and code `AUDIT_RECORDING_FAILED`. The message is `Audit logging is unavailable: <error> Next: fix the audit directory so this user can write it, then start again. The action was not run.` Dispatch is skipped.

A dispatch that returns is the success finish. `isError` is false. The payload is that dictionary. The desktop tools put `ok` true, a `command` string, and `data` in it.

If the following `tool.completed` write throws, the success payload is dropped. The frame is `isError` true and code `AUDIT_RECORDING_FAILED`, with `uncertain_outcome` true and `retryable` false on the payload and on its `error` object. The message is `The desktop action ran, but the audit record could not be written. Check the screen before retrying. Next: fix audit-file permissions for this user. Do not retry until you know whether the action already happened.`

If dispatch throws, `mapServiceError` supplies `code` and `message`. The frame is `isError` true, with `ok` false, `error`, `error_code`, and `message`. `ServiceError.auditRecordingFailed` with the uncertain flag also sets `uncertain_outcome` true and `retryable` false. The `toolFailed` audit write on this path uses `try?`, so a second audit failure still leaves this frame in place.

The `mcp` launch in `main.swift` installs an `AuditEmitter` before `run`. An engine built without one skips the requested and completed writes. A returned dispatch is still `encodeToolResult` with `isError` false.

## encodeToolResult

The payload is serialized with `JSONSerialization` and `.sortedKeys`, then read as UTF-8. Object keys are alphabetical at every level. Arrays keep their order. That text becomes one content item:

- `content` is an array of one object.
- That object's `type` is `text`.
- That object's `text` is the payload JSON.
- `isError` is the flag from `handleToolsCall`.

`encodeDictionaryResponse` wraps it as `jsonrpc` `2.0`, `id` from `JSONRPCId.rawValue`, and `result` set to that object. Serialization uses `.sortedKeys` and leaves the JSON compact. Envelope key order is `id`, `jsonrpc`, `result`. Inside `result` the order is `content`, then `isError`. Inside the content object the order is `text`, then `type`.

The envelope's members are `jsonrpc`, `id`, and `result`. A failed tool is `result.isError` true. The tool's `error` object sits inside the JSON string in `text`.

When the payload cannot be serialized, `encodeToolResult` returns `encodeResponse` for `-32603`, message `Internal error: Failed to serialize tool payload`. When the envelope cannot be serialized, the function returns nil and `run` writes no frame.

## writeStdoutFrame

`writeStdoutFrame` writes the JSON `Data` to `outputHandle`, then writes `Data([0x0A])`. The JSON from `encodeToolResult` ends at the closing brace. The second write is the line feed. One finished call is one line.

`logDiagnostic` writes to the error handle. On this launch that is standard error: `[LACONIQ_MCP] [<ISO-8601 timestamp>] <message>`. Those lines are a separate stream from the result.

## One finished line

`desktop_list_apps` with an empty app list and numeric request id `1` finishes as this line. The next byte is `0x0A`.

```json
{"id":1,"jsonrpc":"2.0","result":{"content":[{"text":"{\"command\":\"list_apps\",\"data\":{\"apps\":[]},\"ok\":true}","type":"text"}],"isError":false}}
```

`result.content[0].text` parses as:

```json
{"command":"list_apps","data":{"apps":[]},"ok":true}
```

A client splits standard output on the line feed and parses one JSON-RPC object per finished call. The tool body is the string in `result.content[0].text`.
