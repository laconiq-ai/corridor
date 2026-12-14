# desktop_human_takeover

LaconIQ Corridor calls `desktop_human_takeover` on the `laconiq-corridor` server.

`initiate` pauses agent actions on that session until `release`. Omit `operator_id` and the server records `human_operator`. The server also treats `takeover` as `initiate`. `checkpoint` is stored on release.

Send each object as one JSON-RPC line on stdin. The blocks below are formatted for reading. The server writes each result object into `result.content[0].text` with sorted keys.

## Schema

This object is the registry entry. `tools/list` returns it with the other tools. Key order inside `properties` can vary.

```json
{
  "name": "desktop_human_takeover",
  "description": "initiate pauses mutating actions until release. release resumes them and can store a checkpoint.",
  "inputSchema": {
    "type": "object",
    "properties": {
      "action": {
        "type": "string",
        "description": "'initiate' or 'release'."
      },
      "operator_id": {
        "type": "string",
        "description": "Identifier of the human operator."
      },
      "reason": {
        "type": "string",
        "description": "Reason for taking over desktop control."
      },
      "checkpoint": {
        "type": "string",
        "description": "Optional state checkpoint on release."
      },
      "session_id": {
        "type": "string",
        "description": "Session identifier (default 'default')."
      }
    },
    "required": [
      "action"
    ],
    "additionalProperties": false
  },
  "readOnlyHint": false,
  "destructiveHint": false
}
```

## Example

### Call 1

Ada takes session `default`. `locked_at` and `takeover_at` are Unix times in seconds. The numbers in the text body are samples.

```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "method": "tools/call",
  "params": {
    "name": "desktop_human_takeover",
    "arguments": {
      "action": "initiate",
      "operator_id": "ada",
      "reason": "Checking the document before the agent continues.",
      "session_id": "default"
    }
  }
}
```

Text body:

```json
{
  "command": "human_takeover",
  "data": {
    "control_state": "human_takeover",
    "locked_at": 1764519600,
    "locked_by": "ada",
    "session_id": "default",
    "takeover_at": 1764519600,
    "takeover_reason": "Checking the document before the agent continues."
  },
  "ok": true
}
```

### Call 2

Release the session and store checkpoint `document-open`.

```json
{
  "jsonrpc": "2.0",
  "id": 2,
  "method": "tools/call",
  "params": {
    "name": "desktop_human_takeover",
    "arguments": {
      "action": "release",
      "checkpoint": "document-open",
      "session_id": "default"
    }
  }
}
```

Text body:

```json
{
  "command": "human_takeover",
  "data": {
    "control_state": "available",
    "last_verified_checkpoint": "document-open",
    "session_id": "default"
  },
  "ok": true
}
```

## Result fields

- While the session is in `human_takeover`, a desktop action on that session fails with error code `HUMAN_TAKEOVER_ACTIVE`.
