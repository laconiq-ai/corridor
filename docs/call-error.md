# Call errors

LaconIQ Corridor writes one JSON object per line on standard output for each MCP request that gets a response. A call that fails uses one of the two objects below. A startup failure exits before any MCP input is read. Those lines are in [Blocked launch](troubleshooting.md). Diagnostic lines on standard error begin with `[LACONIQ_MCP]`.

## JSON-RPC error

This object is a `JSONRPCResponse` encoded by `JSONEncoder`. The server writes it when the line never becomes a tool result.

Fields:

- `jsonrpc` is the string `2.0`.
- `id` is the request id when the server kept one. It is a string, a whole number, or JSON null. A fractional JSON number is truncated to a 64-bit integer. JSON `true` becomes `1` and JSON `false` becomes `0`. An object, an array, or any other JSON value becomes JSON null. A line that is not JSON uses JSON null. A parsed object with no `id` key leaves `id` out of the encoded object.
- `error` is a `JSONRPCError`.

`result` is left unset, so the encoded object has no `result` field.

`JSONRPCError` fields:

- `code` is an integer.
- `message` is a string.
- `data` is optional. Every error the server builds leaves `data` unset, so the encoded object has no `data` field.

| When the server writes it | `code` | `message` |
| --- | --- | --- |
| The line is not a JSON object | `-32700` | `Parse error: Invalid JSON` |
| `jsonrpc` is not the string `2.0`, or `method` is missing or not a string | `-32600` | `Invalid Request: Malformed JSON-RPC 2.0 envelope` |
| `method` is outside `initialize`, `ping`, `tools/list`, and `tools/call` | `-32601` | `Method not found: '<method>'` |
| `tools/call` has no string `params.name` | `-32602` | `Invalid params: Missing required 'name' field in tools/call` |
| `tools/list` cannot encode the tool registry | `-32603` | `Internal error: Failed to serialize tools registry` |
| A tool payload cannot be encoded as JSON text | `-32603` | `Internal error: Failed to serialize tool payload` |
| The server has not handled `initialize`, and the method is neither `initialize` nor `ping` | `-32002` | `Server not initialized: 'initialize' must precede tool requests` |

A missing `params` object, a `params` value that is not an object, and a `name` that is not a string all produce `-32602`. After `initialize` has been handled, `tools/call` is accepted. `ping` is accepted before that.

Method-not-found, invalid params, both internal errors, and server-not-initialized apply when the line includes an `id` key. A line with no `id` key is a notification. The server writes nothing on standard output for it, including a `tools/call` line that omits `id`.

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

Key order on this object follows `JSONEncoder` and can vary. The fields above are the contract.

## Tool failure on tools/call

Once `params.name` is a string, a refused or failed tool is a completed JSON-RPC result. `encodeToolResult` builds it, and `encodeDictionaryResponse` writes it with sorted keys. The tool failure is `result.isError`.

Envelope fields:

- `jsonrpc` is `2.0`.
- `id` is the request id, or JSON null when that id is null.
- `result` is the tool result.

The encoded object is those three fields.

`result` has the same two fields as `CallToolResult`:

- `content` is an array of one object.
- `isError` is `true`.

The content object fields:

- `type` is `text`.
- `text` is one JSON string, with sorted keys.

Parse `text` to read the failure. Every tool-failure payload has these fields:

- `ok` is `false`.
- `error` is an object.
- `error_code` is a string, the same value as `error.code`.
- `message` is a string, the same value as `error.message`.

`error` always has:

- `code`, a string.
- `message`, a string.

Two outcomes also set `uncertain_outcome` to `true` and `retryable` to `false`, both on `error` and on the payload. Those outcomes are an audit write that fails after the desktop action has already run, and a thrown `ServiceError.auditRecordingFailed` whose `uncertainOutcome` is true.

An audit write that fails before the action runs uses `AUDIT_RECORDING_FAILED` and the payload fields are `ok`, `error`, `error_code`, and `message`. Its message is `Audit logging is unavailable: ` plus the error text, then ` Next: fix the audit directory so this user can write it, then start again. The action was not run.`

The post-action audit failure uses this message, plus the uncertain fields: `The desktop action ran, but the audit record could not be written. Check the screen before retrying. Next: fix audit-file permissions for this user. Do not retry until you know whether the action already happened.`

If that payload cannot be serialized, the server writes the JSON-RPC error `-32603` with message `Internal error: Failed to serialize tool payload` instead of this result.

A finished tool uses this same `result` shape with `isError` set to `false`. The dispatcher payload then has `ok` set to `true`.

The server canonicalizes `name` before the tool runs. A name that does not already start with `desktop_` gains that prefix, and `-` becomes `_`. Tool arguments live under `params.arguments`. A missing or non-object `arguments` value becomes an empty object. A missing tool argument such as `app` or `ref` is this tool failure, with code `MISSING_ARGUMENT`. Argument names are in [MCP tools](tools.md).

The string in `error.code` and `error_code` comes from the broker gate, the audit paths above, or `ServiceError.code`.

Broker gate, before the tool runs:

- `KILL_SWITCH_ENGAGED`. The message is `The kill switch is on (<reason>). Desktop actions are stopped. Next: remove the kill switch file or clear kill_switch_engaged in the broker file, then retry.`
- `TOOL_NOT_ALLOWLISTED`. The message names the canonical tool: `Tool '<name>' is not in the broker allowlist. Next: add it to the file named by LACONIQ_MCP_BROKER_CONTEXT, or unset that variable and start again. LaconIQ Corridor starts without a broker file.`
- `CALL_BUDGET_EXHAUSTED`. The message is `The broker call budget for this turn is used up (<calls>/<budget>). Next: start a new turn, or raise the budget in the broker file, then retry.`

Another tool filter that rejects the name also uses `TOOL_NOT_ALLOWLISTED` and the same allowlist sentence. That sentence quotes the `name` argument as sent.

A thrown `ServiceError` uses `ServiceError.code` and `ServiceError.errorDescription`. `ApprovalError`, `ReferenceStoreError`, and `DriverError` go through `ServiceError.from` first, so the string is still a `ServiceError` code. Any other thrown error uses `INTERNAL_ERROR` and that error's `localizedDescription`. A driver or reference-store case that `from` does not map becomes `INTERNAL_ERROR`, and words such as `UNVERIFIED`, `TIMEOUT`, or `ELEMENT_NOT_ACTIONABLE` stay inside `message`.

`ServiceError.code` values:

`TARGET_VERIFICATION_FAILED`, `TAMPERED_TARGET_DIGEST`, `TAMPERED_ARGUMENTS_DIGEST`, `TICKET_ALREADY_CONSUMED`, `TICKET_REJECTED`, `TICKET_INVALIDATED`, `LOCK_ACQUISITION_FAILED`, `ACTION_FAILED`, `STORAGE_IO_ERROR`, `SERIALIZATION_ERROR`, `INTERNAL_ERROR`, `HUMAN_TAKEOVER_ACTIVE`, `MISSING_ARGUMENT`, `INVALID_PARAMETER`, `INVALID_SESSION_ID`, `INVALID_TICKET_ID`, `INVALID_KEY_COMBO`, `DESTRUCTIVE_SHORTCUT_BLOCKED`, `AMBIGUOUS_APP_NAME`, `PILOT_KEYBOARD_DISABLED`, `UNSUPPORTED_OPERATION`, `INVALID_STATUS_TRANSITION`, `ACTION_MISMATCH`, `TARGET_MISMATCH`, `SESSION_SCOPE_MISMATCH`, `CALLER_SCOPE_MISMATCH`, `SPACE_SCOPE_MISMATCH`, `AUDIT_RECORDING_FAILED`, `APP_NOT_FOUND`, `WINDOW_NOT_FOUND`, `ELEMENT_NOT_FOUND`, `SESSION_NOT_FOUND`, `SESSION_EXPIRED`, `LOCATOR_EXPIRED`, `TICKET_NOT_FOUND`, `PERMISSION_DENIED`, `STORAGE_PERMISSION_DENIED`, `INSECURE_STORAGE`, `APPROVAL_REQUIRED`, `TICKET_NOT_APPROVED`, `TICKET_EXPIRED`.

An unknown canonical name is `UNSUPPORTED_OPERATION`. An action that still needs a person is `APPROVAL_REQUIRED`. See [Approval](approval.md). A thrown `ServiceError.auditRecordingFailed` uses `AUDIT_RECORDING_FAILED: ` plus the reason. When `uncertainOutcome` is true, the message also contains ` The desktop may already have changed.` It then continues ` Next: fix audit-file permissions for this user, check the screen, then retry only if the action did not already happen.`

`desktop_snapshot` without `app` produces this result. The process writes it as one compact line with sorted keys. The `text` value is the payload encoded as one string. The example below is broken across lines so the fields are readable.

```json
{
  "id": 1,
  "jsonrpc": "2.0",
  "result": {
    "content": [
      {
        "text": "{\"error\":{\"code\":\"MISSING_ARGUMENT\",\"message\":\"MISSING_ARGUMENT: Missing required argument 'app'. Usage: Parameter 'app' is required Next: pass that argument and retry.\"},\"error_code\":\"MISSING_ARGUMENT\",\"message\":\"MISSING_ARGUMENT: Missing required argument 'app'. Usage: Parameter 'app' is required Next: pass that argument and retry.\",\"ok\":false}",
        "type": "text"
      }
    ],
    "isError": true
  }
}
```

The parsed payload is:

```json
{
  "error": {
    "code": "MISSING_ARGUMENT",
    "message": "MISSING_ARGUMENT: Missing required argument 'app'. Usage: Parameter 'app' is required Next: pass that argument and retry."
  },
  "error_code": "MISSING_ARGUMENT",
  "message": "MISSING_ARGUMENT: Missing required argument 'app'. Usage: Parameter 'app' is required Next: pass that argument and retry.",
  "ok": false
}
```
