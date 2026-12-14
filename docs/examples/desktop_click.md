# desktop_click

LaconIQ Corridor calls `desktop_click` on the `laconiq-corridor` server.

`corridor mcp` asks for a human approval ticket before a click. The first call sends `ref`. A person runs `corridor approve` with the returned ticket id. The retry sends the same `ref` and `approval_ticket`. The ticket is single-use. This server cannot approve its own tickets.

Send each object as one JSON-RPC line on stdin. The blocks below are formatted for reading. The server writes each result object into `result.content[0].text` with sorted keys.

## Schema

This object is the registry entry. `tools/list` returns it with the other tools. Key order inside `properties` can vary.

```json
{
  "name": "desktop_click",
  "description": "Press an element with AXPress or AXConfirm. No pointer click is sent. When approval is required, this returns a ticket instead of pressing.",
  "inputSchema": {
    "type": "object",
    "properties": {
      "ref": {
        "type": "string",
        "description": "Element reference ID (e.g. '@s1:e2')."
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
      "ref"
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
    "name": "desktop_click",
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
  "action": "click",
  "expiresAt": 1764520500,
  "expires_at": 1764520500,
  "instructions": "A person runs 'corridor approve 7c2a9e14-6b0f-4d33-9a81-1f0e5c8b2d44' in a terminal, then retries the same action with approval_ticket.",
  "message": "Action 'click' requires approval before execution.",
  "ok": false,
  "refId": "@s1:e2",
  "ref_id": "@s1:e2",
  "status": "approval_required",
  "targetDigest": "1111111111111111111111111111111111111111111111111111111111111111",
  "target_digest": "1111111111111111111111111111111111111111111111111111111111111111",
  "ticketId": "7c2a9e14-6b0f-4d33-9a81-1f0e5c8b2d44",
  "ticket_id": "7c2a9e14-6b0f-4d33-9a81-1f0e5c8b2d44"
}
```

### Call 2

Retry after `corridor approve 7c2a9e14-6b0f-4d33-9a81-1f0e5c8b2d44`.

```json
{
  "jsonrpc": "2.0",
  "id": 2,
  "method": "tools/call",
  "params": {
    "name": "desktop_click",
    "arguments": {
      "ref": "@s1:e2",
      "approval_ticket": "7c2a9e14-6b0f-4d33-9a81-1f0e5c8b2d44",
      "session_id": "default"
    }
  }
}
```

Text body:

```json
{
  "command": "click",
  "data": {
    "action": "click",
    "durationMs": 4.2,
    "isRetryable": false,
    "message": "Clicked element '@s1:e2' via native AXPress action.",
    "metadata": {
      "actionType": "AXPress",
      "role": "AXButton"
    },
    "outcome": "confirmed",
    "sideEffectState": "confirmed",
    "targetRefId": "@s1:e2"
  },
  "ok": true
}
```

## Result fields

- The click uses a native accessibility press. The pointer stays where it is.
- Digest fields in the ticket body are 64-character hex samples. `expiresAt` and `expires_at` are the same Unix time in seconds.
- `durationMs` is measured on the machine. The number above is a sample.
