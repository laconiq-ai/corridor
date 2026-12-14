# desktop_session_status

LaconIQ Corridor calls `desktop_session_status` on the `laconiq-corridor` server.

Omit `session_id` and the server reads session `default`. `control_state` is `available`, `agent_locked`, `human_takeover`, or `suspended`.

Send each object as one JSON-RPC line on stdin. The blocks below are formatted for reading. The server writes each result object into `result.content[0].text` with sorted keys.

## Schema

This object is the registry entry. `tools/list` returns it with the other tools. Key order inside `properties` can vary.

```json
{
  "name": "desktop_session_status",
  "description": "Read the session control state (available, agent_locked, human_takeover, or suspended) and the lock holder.",
  "inputSchema": {
    "type": "object",
    "properties": {
      "session_id": {
        "type": "string",
        "description": "Session identifier (default 'default')."
      }
    },
    "required": [],
    "additionalProperties": false
  },
  "readOnlyHint": true,
  "destructiveHint": false
}
```

## Example

### Call

Read session `default`. Empty lock fields are omitted.

```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "method": "tools/call",
  "params": {
    "name": "desktop_session_status",
    "arguments": {
      "session_id": "default"
    }
  }
}
```

Text body:

```json
{
  "command": "session_status",
  "data": {
    "control_state": "available",
    "session_id": "default"
  },
  "ok": true
}
```

## Result fields

- `isError` is false.
