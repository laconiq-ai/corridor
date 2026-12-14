# desktop_type

LaconIQ Corridor calls `desktop_type` on the `laconiq-corridor` server.

Typing is enabled on `corridor mcp`. The action still waits for a person to approve the ticket. `clearFirst` clears the field before the characters are sent. The retry must send the same `ref`, `text`, and `clearFirst`.

Send each object as one JSON-RPC line on stdin. The blocks below are formatted for reading. The server writes each result object into `result.content[0].text` with sorted keys.

## Schema

This object is the registry entry. `tools/list` returns it with the other tools. Key order inside `properties` can vary.

```json
{
  "name": "desktop_type",
  "description": "Type text into an element when typing is enabled. clearFirst clears the field first. When approval is required, this returns a ticket instead of typing.",
  "inputSchema": {
    "type": "object",
    "properties": {
      "ref": {
        "type": "string",
        "description": "Element reference ID (e.g. '@s1:e2')."
      },
      "text": {
        "type": "string",
        "description": "Text to type into the element."
      },
      "clearFirst": {
        "type": "boolean",
        "description": "If true, clears existing field contents before typing."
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
      "text"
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
    "name": "desktop_type",
    "arguments": {
      "ref": "@s1:e2",
      "text": "Hello",
      "clearFirst": true,
      "session_id": "default"
    }
  }
}
```

Text body. `isError` is false, and `ok` is false:

```json
{
  "action": "type",
  "expiresAt": 1764520500,
  "expires_at": 1764520500,
  "instructions": "A person runs 'corridor approve 8d3b0f25-7c10-4e44-ab92-2a1f6d9c3e55' in a terminal, then retries the same action with approval_ticket.",
  "message": "Action 'type' requires approval before execution.",
  "ok": false,
  "refId": "@s1:e2",
  "ref_id": "@s1:e2",
  "status": "approval_required",
  "targetDigest": "1111111111111111111111111111111111111111111111111111111111111111",
  "target_digest": "1111111111111111111111111111111111111111111111111111111111111111",
  "ticketId": "8d3b0f25-7c10-4e44-ab92-2a1f6d9c3e55",
  "ticket_id": "8d3b0f25-7c10-4e44-ab92-2a1f6d9c3e55"
}
```

### Call 2

Retry after `corridor approve 8d3b0f25-7c10-4e44-ab92-2a1f6d9c3e55`. The retry repeats `ref`, `text`, and `clearFirst`.

```json
{
  "jsonrpc": "2.0",
  "id": 2,
  "method": "tools/call",
  "params": {
    "name": "desktop_type",
    "arguments": {
      "ref": "@s1:e2",
      "text": "Hello",
      "clearFirst": true,
      "approval_ticket": "8d3b0f25-7c10-4e44-ab92-2a1f6d9c3e55",
      "session_id": "default"
    }
  }
}
```

Text body:

```json
{
  "command": "type",
  "data": {
    "action": "type",
    "durationMs": 0,
    "isRetryable": false,
    "message": "Dispatched typed text to element '@s1:e2'.",
    "metadata": {},
    "outcome": "acknowledged",
    "sideEffectState": "acknowledged",
    "targetRefId": "@s1:e2"
  },
  "ok": true
}
```

## Result fields

- A completed type is `acknowledged`: the characters were dispatched.
- The typed string stays out of the result message.
