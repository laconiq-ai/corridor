# Killed tool call

People read **LaconIQ Corridor**.

A `tools/call` for a tool the broker kill switch has removed is one JSON-RPC 2.0 result on standard output. `result.isError` is true. The string in `result.content` is JSON whose `error.code` is `KILL_SWITCH_ENGAGED`.

## The call that returns this frame

`laconiq-corridor mcp` and `laconiq-corridor --mcp` build `MCPServerEngine` in `Sources/laconiq-corridor/main.swift` and call `run()`. `corridor mcp` and `corridor --mcp` are that same executable. The output handle is standard output.

The gate is installed when `LACONIQ_MCP_BROKER_CONTEXT` is a non-empty path and the broker file loads. That launch sets `toolFilter` to `BrokerAllowlistGate(policy: ctx.effectivePolicy)`. [Broker kill switch](kill-switch.md) records the two checks that turn the switch on. While either check is on, `handleToolsList` keeps no registry entry. `tools/list` answers with `"tools": []`.

`processMessage` calls `handleToolsCall` for method `tools/call` when the line has an `id` key and the state is anything other than `uninitialized`. `params` is used when it is an object. A missing `params`, or a `params` that is not an object, arrives as an empty object.

`handleToolsCall` in `Sources/LaconiqCore/Protocol/MCPServerEngine.swift` returns this frame when `params.name` is a string, `toolFilter` is a `BrokerAllowlistGate`, and `evaluateToolCall` returns `.denied` with reason `.killSwitchEngaged`.

`evaluateToolCall` in `Sources/LaconiqCore/Governance/BrokerAllowlistGate.swift` tests the controller first.

When `killSwitchController.isEngaged` is true, the reason is the string `engagementReason` returns. When that string is nil, the reason is `kill switch engaged`.

The launch builds that controller with `KillSwitchController()`. No custom path is passed. No context checker is passed. The launch never calls `engage`, so the in-memory flag stays off. `isEngaged` is true while the kill-switch path exists. `engagementReason` then returns `Kill switch engaged via file: ` followed by `path.path`.

`LACONIQ_KILL_SWITCH_FILE`, when set to a non-empty string, is that path. Otherwise the path is `kill_switch` inside `laconiq-corridor-<user id>` under `TMPDIR`, or under `/tmp` when `TMPDIR` is unset. The user id is the process owner's numeric id. The file contents are unread. The call checks the path again.

When the controller is not engaged and the loaded policy has `killSwitchEngaged` true, the reason is `policy flag kill_switch_engaged=true`. The launch copies `effective_policy` once at startup (`effectivePolicy` is the other spelling) and keeps that copy. `policyProvider` is nil on this gate, so the call reads the startup copy. That reason string is the same when the flag was loaded from `kill_switch_engaged` and when it was loaded from `killSwitchEngaged`.

Both denials return before the allowlist and before the per-turn call budget. `callsMade` stays at its current count. `dispatchToolExecution` stays uncalled.

The handler then attempts a `tool.failed` audit event with `outcome` `denied`, `errorCode` `KILL_SWITCH_ENGAGED`, and `executionTimeMs` `0`. The `mcp` launch installs an `AuditEmitter` before `run`. A throw from that write is discarded. The frame below is still the return.

`evaluateToolCall` receives the name `handleToolsCall` already canonicalized, and these branches return before `BrokerAllowlistGate.canonicalizeToolName`. The payload has no tool name. A call for any string `name` takes this frame while the switch is on, including each name `tools/list` removed.

A line with no `id` key is a notification. `processMessage` returns nil, and standard output gets no frame. Standard error records `Absorbed notification: tools/call` inside a `[LACONIQ_MCP]` line.

While the state is `uninitialized`, a `tools/call` that has an `id` returns JSON-RPC `-32002` with message `Server not initialized: 'initialize' must precede tool requests`. `handleToolsCall` stays uncalled. `initialize` sets the state to `initializing` before its own result is written, so the next `tools/call` with an `id` enters `handleToolsCall`.

A `params.name` that is missing, or that is not a string, returns JSON-RPC `-32602` with message `Invalid params: Missing required 'name' field in tools/call`.

## The result

`GateDenialReason.errorCode` for `.killSwitchEngaged` is `KILL_SWITCH_ENGAGED`.

`GateDenialReason.message` is:

`The kill switch is on (<reason>). Desktop actions are stopped. Next: remove the kill switch file or clear kill_switch_engaged in the broker file, then retry.`

`<reason>` is the string chosen above.

`encodeToolResult` is called with `isError` true and this payload:

- `ok` is false.
- `error.code` is `KILL_SWITCH_ENGAGED`.
- `error.message` is the sentence above.
- `error_code` is `KILL_SWITCH_ENGAGED`.
- `message` is the same sentence.

The payload is serialized with `JSONSerialization` and `.sortedKeys`, then read as UTF-8. That text is one content item. `type` is `text`. `isError` on the result is true.

`encodeDictionaryResponse` sets `jsonrpc` to `2.0`, copies the request id from `JSONRPCId.rawValue`, and sets `result` to that object. Serialization uses `.sortedKeys` and leaves the JSON compact. Envelope key order is `id`, `jsonrpc`, `result`. Inside `result` the order is `content`, then `isError`. Inside the content object the order is `text`, then `type`. Inside the payload the order is `error`, `error_code`, `message`, `ok`. Inside `error` the order is `code`, then `message`.

A numeric id is a JSON number. A string id is a JSON string. An `id` of null is JSON null.

`writeStdoutFrame` writes those bytes and then a single line feed (`0x0A`). [Stdout frames](frames.md) describes that writer.

When the payload cannot be serialized, `encodeToolResult` returns `encodeResponse` for `-32603`, message `Internal error: Failed to serialize tool payload`. The payload on this denial is one boolean and strings, and the function takes the result path above.

## Example

The policy flag is on, the kill-switch file is absent, and the request id is `1`. The process writes one compact line. The object below is broken across lines so the fields are readable.

```json
{
  "id": 1,
  "jsonrpc": "2.0",
  "result": {
    "content": [
      {
        "text": "{\"error\":{\"code\":\"KILL_SWITCH_ENGAGED\",\"message\":\"The kill switch is on (policy flag kill_switch_engaged=true). Desktop actions are stopped. Next: remove the kill switch file or clear kill_switch_engaged in the broker file, then retry.\"},\"error_code\":\"KILL_SWITCH_ENGAGED\",\"message\":\"The kill switch is on (policy flag kill_switch_engaged=true). Desktop actions are stopped. Next: remove the kill switch file or clear kill_switch_engaged in the broker file, then retry.\",\"ok\":false}",
        "type": "text"
      }
    ],
    "isError": true
  }
}
```

The parsed `text` is:

```json
{
  "error": {
    "code": "KILL_SWITCH_ENGAGED",
    "message": "The kill switch is on (policy flag kill_switch_engaged=true). Desktop actions are stopped. Next: remove the kill switch file or clear kill_switch_engaged in the broker file, then retry."
  },
  "error_code": "KILL_SWITCH_ENGAGED",
  "message": "The kill switch is on (policy flag kill_switch_engaged=true). Desktop actions are stopped. Next: remove the kill switch file or clear kill_switch_engaged in the broker file, then retry.",
  "ok": false
}
```

When the kill-switch file exists, `<reason>` is `Kill switch engaged via file: <path>`. `<path>` is `killFilePath.path`. `error.code`, `error_code`, `ok`, and `isError` stay as in the example.

When `engagementReason` is nil, `<reason>` is `kill switch engaged`.
