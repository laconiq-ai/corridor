# Uncertain outcome

People read LaconIQ Corridor.

`uncertain_outcome` and `retryable` are JSON booleans on a failed `tools/call`. `handleToolsCall` in `Sources/LaconiqCore/Protocol/MCPServerEngine.swift` writes them. It writes the pair on the tool payload and the same pair inside that payload's `error` object. The values it writes are `uncertain_outcome` `true` and `retryable` `false`.

Two failures write that pair. The caller receives them inside `result.content[0].text` on a JSON-RPC 2.0 result whose `isError` is `true`.

## tool.completed throws after the action returns

`laconiq-corridor mcp` and `laconiq-corridor --mcp` build an `AuditEmitter` in `Sources/laconiq-corridor/main.swift` and pass it to `MCPServerEngine`. `corridor mcp` and `corridor --mcp` start that same executable. With an emitter installed, `handleToolsCall` writes a `tool.requested` event, calls `dispatchToolExecution`, then writes a `tool.completed` event.

`dispatchToolExecution` has returned a payload. `emit` for `tool.completed` throws. The catch drops that payload and returns `encodeToolResult` with `isError` true. The dictionary is the fixed object below.

`error.code` and `error_code` are `AUDIT_RECORDING_FAILED`. `message` and `error.message` are both:

`The desktop action ran, but the audit record could not be written. Check the screen before retrying. Next: fix audit-file permissions for this user. Do not retry until you know whether the action already happened.`

`ok` is `false`. `retryable` is `false` on `error` and on the payload. `uncertain_outcome` is `true` on `error` and on the payload.

Every error from that `emit` takes this return. The `AuditError` cases are `lockAcquisitionFailed`, `storagePermissionDenied`, `fileOwnershipMismatch`, `serializationFailed`, `logVerificationFailed`, and `auditWriteFailed`.

## dispatch throws auditRecordingFailed with uncertainOutcome true

The `catch` on `dispatchToolExecution` calls `mapServiceError`, attempts a `tool.failed` audit write with `try?`, then builds `ok` false, `error` with `code` and `message`, `error_code`, and `message`.

The thrown value is `ServiceError.auditRecordingFailed` and its `uncertainOutcome` is `true`. The catch then sets `uncertain_outcome` to `true` and `retryable` to `false` on `error` and on the payload.

The case is `auditRecordingFailed(reason: String, uncertainOutcome: Bool)` in `Sources/LaconiqCore/Service/ServiceTypes.swift`. `code` is `AUDIT_RECORDING_FAILED`. `exitCode` is `1`. `errorDescription` is `AUDIT_RECORDING_FAILED: ` plus the reason, then ` The desktop may already have changed.`, then ` Next: fix audit-file permissions for this user, check the screen, then retry only if the action did not already happen.`

`ServiceError` conforms to `LocalizedError`. `mapServiceError` returns that case's `code` and `localizedDescription`, so the description above is the caller's `message` and `error.message`.

`handleToolsCall` matches that case. No call site constructs `ServiceError.auditRecordingFailed`. [Exit codes](exit-map.md) records that. `corridor mcp` installs the emitter, so a throw from `tool.completed` is the failure that returns the two booleans on that launch. The match above would return them for a thrown `auditRecordingFailed` whose `uncertainOutcome` is true.

A throw from the `tool.failed` write is discarded. The frame still carries the two booleans when this match succeeded.

When `uncertainOutcome` is `false`, the `if case` match fails. The caller receives `ok` false, `error.code`, `error.message`, `error_code`, and `message`. The description is `AUDIT_RECORDING_FAILED: ` plus the reason, then ` Next: fix audit-file permissions for this user, check the screen, then retry only if the action did not already happen.`

## The line on standard output

`encodeToolResult` serializes the payload with `JSONSerialization` and `.sortedKeys`, then stores that UTF-8 text as `result.content[0].text` with `type` `text`. `result.isError` is `true`. `encodeDictionaryResponse` serializes the envelope with `.sortedKeys`. Envelope order is `id`, `jsonrpc` `2.0`, `result`. Inside `result` the order is `content`, then `isError`. Inside the content object the order is `text`, then `type`.

`run` passes those bytes to `writeStdoutFrame`, which writes them and then a single line feed (`0x0A`).

For numeric request id `1`, the `tool.completed` failure is this object. The process writes it as one compact line. The `text` value is the payload encoded as one string. The example below is broken across lines so the fields are readable.

```json
{
  "id": 1,
  "jsonrpc": "2.0",
  "result": {
    "content": [
      {
        "text": "{\"error\":{\"code\":\"AUDIT_RECORDING_FAILED\",\"message\":\"The desktop action ran, but the audit record could not be written. Check the screen before retrying. Next: fix audit-file permissions for this user. Do not retry until you know whether the action already happened.\",\"retryable\":false,\"uncertain_outcome\":true},\"error_code\":\"AUDIT_RECORDING_FAILED\",\"message\":\"The desktop action ran, but the audit record could not be written. Check the screen before retrying. Next: fix audit-file permissions for this user. Do not retry until you know whether the action already happened.\",\"ok\":false,\"retryable\":false,\"uncertain_outcome\":true}",
        "type": "text"
      }
    ],
    "isError": true
  }
}
```

`result.content[0].text` parses as:

```json
{
  "error": {
    "code": "AUDIT_RECORDING_FAILED",
    "message": "The desktop action ran, but the audit record could not be written. Check the screen before retrying. Next: fix audit-file permissions for this user. Do not retry until you know whether the action already happened.",
    "retryable": false,
    "uncertain_outcome": true
  },
  "error_code": "AUDIT_RECORDING_FAILED",
  "message": "The desktop action ran, but the audit record could not be written. Check the screen before retrying. Next: fix audit-file permissions for this user. Do not retry until you know whether the action already happened.",
  "ok": false,
  "retryable": false,
  "uncertain_outcome": true
}
```

A client splits standard output on the line feed, parses one JSON-RPC object, and parses `text` to read the booleans. The copy on the payload and the copy inside `error` are the same values.

When dispatch threw `ServiceError.auditRecordingFailed` with `uncertainOutcome` true, `text` has the same keys. Both message fields are `AUDIT_RECORDING_FAILED: <reason> The desktop may already have changed. Next: fix audit-file permissions for this user, check the screen, then retry only if the action did not already happen.`

If the payload cannot be serialized, `encodeToolResult` returns JSON-RPC error `-32603` with message `Internal error: Failed to serialize tool payload`.

## Payloads that leave the booleans out

`tool.requested` throws before `dispatchToolExecution`. `isError` is true. `error.code` and `error_code` are `AUDIT_RECORDING_FAILED`. `message` and `error.message` are `Audit logging is unavailable: ` plus the thrown error's `localizedDescription`, then ` Next: fix the audit directory so this user can write it, then start again. The action was not run.` The payload fields are `ok`, `error` (`code` and `message`), `error_code`, and `message`. Dispatch is skipped.

Any other error thrown by `dispatchToolExecution` uses `mapServiceError` and those same four fields. A `ServiceError` contributes `code` and `localizedDescription`. `ApprovalError`, `ReferenceStoreError`, and `DriverError` go through `ServiceError.from` first. Any other thrown error uses `INTERNAL_ERROR` and that error's `localizedDescription`.

A broker denial from `BrokerAllowlistGate.evaluateToolCall`, and a tool filter that rejects the name with `TOOL_NOT_ALLOWLISTED`, use those four fields and the denial's code and message. The `tool.failed` write on a denial uses `try?`.

A missing `params.name` returns `encodeResponse` with JSON-RPC error `-32602` and message `Invalid params: Missing required 'name' field in tools/call`.

`printJSONError` in `Sources/LaconiqCore/CLI/CLIRunner.swift` writes `ok`, `code`, `error_code`, `message`, `error` (the message string), `exit_code`, and `exitCode`. Those are the keys on a terminal failure. `auditRecordingFailed` maps to exit `1` and code `AUDIT_RECORDING_FAILED`.

`AuditEmitter()` throwing during `mcp` startup writes `[LACONIQ_FATAL] Audit logging could not start: <error> Next: confirm this user can write the temporary directory, then start again.` to standard error and exits `1`, before `run`.

`MCPServer` in `Sources/laconiq-corridor/MCPServer.swift` builds `MCPServerEngine` with no audit emitter. That engine skips the `tool.requested` and `tool.completed` writes. A dispatch that returns is `encodeToolResult` with `isError` false and the dispatch dictionary.

Stdout framing for a finished call is in [Stdout frames](frames.md). The tool-failure shape is in [Call errors](call-error.md). The `AUDIT_RECORDING_FAILED` next step is in [Errors](errors.md).
