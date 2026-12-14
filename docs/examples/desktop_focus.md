# desktop_focus

LaconIQ Corridor calls `desktop_focus` on the `laconiq-corridor` server.

Focus changes the focused element. `corridor mcp` still asks for a human approval ticket. The published input schema lists `ref` and `session_id`. The server also reads `approval_ticket` on the retry.

Send each object as one JSON-RPC line on stdin. The blocks below are formatted for reading. The server writes each result object into `result.content[0].text` with sorted keys.

## Schema

This object is the registry entry. `tools/list` returns it with the other tools. Key order inside `properties` can vary.

```json
{
  "name": "desktop_focus",
  "description": "Set the accessibility focused attribute on an element. When approval is required, this returns a ticket instead of focusing.",
  "inputSchema": {
    "type": "object",
    "properties": {
      "ref": {
        "type": "string",
        "description": "Element reference ID (e.g. '@s1:e2')."
      },
      "session_id": {
        "type": "string",
        "description": "Session identifier where the ref was captured (default 'default')."
      }
    },
    "required": [
      "ref"
    ],
    "additionalProperties": false
  },
  "readOnlyHint": false,
  "destructiveHint": false
}
```

## Example

### Call 1

First call, using the published arguments.

```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "method": "tools/call",
  "params": {
    "name": "desktop_focus",
    "arguments": {
      "ref": "@s1:e2",
      "session_id": "default"
    }
  }
}
```

Text body. `isError` is false, and `ok` is false:

```json
{
  "action": "focus",
  "expiresAt": 1764520500,
  "expires_at": 1764520500,
  "instructions": "A person runs 'corridor approve a05d2147-9e32-4066-cd14-4c318fbe5077' in a terminal, then retries the same action with approval_ticket.",
  "message": "Action 'focus' requires approval before execution.",
  "ok": false,
  "refId": "@s1:e2",
  "ref_id": "@s1:e2",
  "status": "approval_required",
  "targetDigest": "1111111111111111111111111111111111111111111111111111111111111111",
  "target_digest": "1111111111111111111111111111111111111111111111111111111111111111",
  "ticketId": "a05d2147-9e32-4066-cd14-4c318fbe5077",
  "ticket_id": "a05d2147-9e32-4066-cd14-4c318fbe5077"
}
```

### Call 2

Retry after `corridor approve a05d2147-9e32-4066-cd14-4c318fbe5077`. This call adds `approval_ticket`, which the server reads.

```json
{
  "jsonrpc": "2.0",
  "id": 2,
  "method": "tools/call",
  "params": {
    "name": "desktop_focus",
    "arguments": {
      "ref": "@s1:e2",
      "session_id": "default",
      "approval_ticket": "a05d2147-9e32-4066-cd14-4c318fbe5077"
    }
  }
}
```

Text body:

```json
{
  "command": "focus",
  "data": {
    "action": "focus",
    "durationMs": 4.2,
    "isRetryable": false,
    "message": "Element '@s1:e2' focused successfully.",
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

- `destructiveHint` is false. The approval gate still applies on this launch.
