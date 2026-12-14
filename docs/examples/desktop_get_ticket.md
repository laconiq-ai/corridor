# desktop_get_ticket

LaconIQ Corridor calls `desktop_get_ticket` on the `laconiq-corridor` server.

The response is a redacted ticket: action, ref, role, status, both digests, created and expiry times, and review instructions. Argument values stay off this view.

Send each object as one JSON-RPC line on stdin. The blocks below are formatted for reading. The server writes each result object into `result.content[0].text` with sorted keys.

## Schema

This object is the registry entry. `tools/list` returns it with the other tools. Key order inside `properties` can vary.

```json
{
  "name": "desktop_get_ticket",
  "description": "Read a ticket's id, action, ref, role, status, target digest, arguments digest, and expiry. Typed text and field values are not included.",
  "inputSchema": {
    "type": "object",
    "properties": {
      "ticket_id": {
        "type": "string",
        "description": "Approval ticket ID to inspect."
      }
    },
    "required": [
      "ticket_id"
    ],
    "additionalProperties": false
  },
  "readOnlyHint": true,
  "destructiveHint": false
}
```

## Example

### Call

Read the click ticket while it is pending.

```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "method": "tools/call",
  "params": {
    "name": "desktop_get_ticket",
    "arguments": {
      "ticket_id": "7c2a9e14-6b0f-4d33-9a81-1f0e5c8b2d44"
    }
  }
}
```

Text body:

```json
{
  "command": "get_ticket",
  "data": {
    "action": "click",
    "arguments_digest": "2222222222222222222222222222222222222222222222222222222222222222",
    "created_at": 1764519600,
    "expires_at": 1764520500,
    "instructions": "A person runs 'corridor approve 7c2a9e14-6b0f-4d33-9a81-1f0e5c8b2d44' in a terminal, then retries the same action with approval_ticket.",
    "ref_id": "@s1:e2",
    "role": "AXButton",
    "status": "pending",
    "target_digest": "1111111111111111111111111111111111111111111111111111111111111111",
    "ticket_id": "7c2a9e14-6b0f-4d33-9a81-1f0e5c8b2d44"
  },
  "ok": true
}
```

## Result fields

- A person approves from a terminal with `corridor approve 7c2a9e14-6b0f-4d33-9a81-1f0e5c8b2d44`. This server has no approve tool.
- An unknown id fails the call with `isError` true and error code `TICKET_NOT_FOUND`.
