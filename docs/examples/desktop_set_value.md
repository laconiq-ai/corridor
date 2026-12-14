# desktop_set_value

LaconIQ Corridor calls `desktop_set_value` on the `laconiq-corridor` server.

This writes the accessibility value attribute. The keyboard stays idle. The retry must send the same `ref` and `value`.

Send each object as one JSON-RPC line on stdin. The blocks below are formatted for reading. The server writes each result object into `result.content[0].text` with sorted keys.

## Schema

This object is the registry entry. `tools/list` returns it with the other tools. Key order inside `properties` can vary.

```json
{
  "name": "desktop_set_value",
  "description": "Set an element's accessibility value without sending keystrokes. When approval is required, this returns a ticket instead of writing.",
  "inputSchema": {
    "type": "object",
    "properties": {
      "ref": {
        "type": "string",
        "description": "Element reference ID (e.g. '@s1:e2')."
      },
      "value": {
        "type": "string",
        "description": "New value to set."
      },
      "approval_ticket": {
        "type": "string",
        "description": "Pre-approved ticket ID if resuming an action that previously required approval."
      },
      "session_id": {
        "type": "string",
        "description": "Session identifier where the ref was captured (default 'default')."
      }
    },
    "required": [
      "ref",
      "value"
    ],
    "additionalProperties": false
  },
  "readOnlyHint": false,
  "destructiveHint": true
}
```

## Example

### Call 1

First call, before a person approves.

```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "method": "tools/call",
  "params": {
    "name": "desktop_set_value",
    "arguments": {
      "ref": "@s1:e2",
      "value": "Hello",
      "session_id": "default"
    }
  }
}
```

Text body. `isError` is false, and `ok` is false:

```json
{
  "action": "set-value",
  "expiresAt": 1764520500,
  "expires_at": 1764520500,
  "instructions": "A person runs 'corridor approve 9e4c1036-8d21-4f55-bc03-3b207ead4f66' in a terminal, then retries the same action with approval_ticket.",
  "message": "Action 'set-value' requires approval before execution.",
  "ok": false,
  "refId": "@s1:e2",
  "ref_id": "@s1:e2",
  "status": "approval_required",
  "targetDigest": "1111111111111111111111111111111111111111111111111111111111111111",
  "target_digest": "1111111111111111111111111111111111111111111111111111111111111111",
  "ticketId": "9e4c1036-8d21-4f55-bc03-3b207ead4f66",
  "ticket_id": "9e4c1036-8d21-4f55-bc03-3b207ead4f66"
}
```

### Call 2

Retry after `corridor approve 9e4c1036-8d21-4f55-bc03-3b207ead4f66`.

```json
{
  "jsonrpc": "2.0",
  "id": 2,
  "method": "tools/call",
  "params": {
    "name": "desktop_set_value",
    "arguments": {
      "ref": "@s1:e2",
      "value": "Hello",
      "approval_ticket": "9e4c1036-8d21-4f55-bc03-3b207ead4f66",
      "session_id": "default"
    }
  }
}
```

Text body:

```json
{
  "command": "set_value",
  "data": {
    "action": "set-value",
    "durationMs": 4.2,
    "isRetryable": false,
    "message": "Successfully set value on element '@s1:e2'.",
    "metadata": {
      "refId": "@s1:e2",
      "role": "AXTextArea"
    },
    "outcome": "confirmed",
    "sideEffectState": "confirmed",
    "targetRefId": "@s1:e2"
  },
  "ok": true
}
```

## Result fields

- The result message leaves `value` out. The envelope command is `set_value`. The action name inside the ticket and the result is `set-value`.
