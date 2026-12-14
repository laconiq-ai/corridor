# desktop_reject_ticket

LaconIQ Corridor calls `desktop_reject_ticket` on the `laconiq-corridor` server.

Rejection is permanent. `ticket_id` is required. `rejected_by` and `reason` are stored on the ticket when they are sent.

Send each object as one JSON-RPC line on stdin. The blocks below are formatted for reading. The server writes each result object into `result.content[0].text` with sorted keys.

## Schema

This object is the registry entry. `tools/list` returns it with the other tools. Key order inside `properties` can vary.

```json
{
  "name": "desktop_reject_ticket",
  "description": "Reject a pending approval ticket so it cannot be used.",
  "inputSchema": {
    "type": "object",
    "properties": {
      "ticket_id": {
        "type": "string",
        "description": "Approval ticket ID to reject."
      },
      "rejected_by": {
        "type": "string",
        "description": "Identity of the person rejecting."
      },
      "reason": {
        "type": "string",
        "description": "Reason for ticket rejection."
      }
    },
    "required": [
      "ticket_id"
    ],
    "additionalProperties": false
  },
  "readOnlyHint": false,
  "destructiveHint": false
}
```

## Example

### Call

Reject the click ticket. Nil fields are omitted. Digest fields are 64-character hex samples.

```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "method": "tools/call",
  "params": {
    "name": "desktop_reject_ticket",
    "arguments": {
      "ticket_id": "7c2a9e14-6b0f-4d33-9a81-1f0e5c8b2d44",
      "rejected_by": "ada",
      "reason": "Wrong button."
    }
  }
}
```

Text body:

```json
{
  "command": "reject_ticket",
  "data": {
    "action": "click",
    "argumentsDigest": "2222222222222222222222222222222222222222222222222222222222222222",
    "createdAt": 1764519600,
    "expiresAt": 1764520500,
    "locator": {
      "bundleId": "com.apple.TextEdit",
      "createdAt": 1764519600,
      "expiresAt": 1764520500,
      "identifier": "saveButton",
      "isSecure": false,
      "pathIndices": [
        0,
        1
      ],
      "processStartTime": 1764510000,
      "refId": "@s1:e2",
      "role": "AXButton",
      "rootKind": "application",
      "targetPid": 412
    },
    "metadata": {},
    "refId": "@s1:e2",
    "rejectedBy": "ada",
    "rejectionReason": "Wrong button.",
    "sessionId": "default",
    "status": "rejected",
    "targetDigest": "1111111111111111111111111111111111111111111111111111111111111111",
    "ticketId": "7c2a9e14-6b0f-4d33-9a81-1f0e5c8b2d44"
  },
  "ok": true
}
```

## Result fields

- `status` becomes `rejected`. A rejected ticket cannot be used as `approval_ticket`.
