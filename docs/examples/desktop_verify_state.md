# desktop_verify_state

LaconIQ Corridor calls `desktop_verify_state` on the `laconiq-corridor` server.

A live element is confirmed when it still verifies and `expected_role` matches the locator role. `expected_value` and `expected_desc` choose the outcome when the locator is missing from the session.

Send each object as one JSON-RPC line on stdin. The blocks below are formatted for reading. The server writes each result object into `result.content[0].text` with sorted keys.

## Schema

This object is the registry entry. `tools/list` returns it with the other tools. Key order inside `properties` can vary.

```json
{
  "name": "desktop_verify_state",
  "description": "Compare a stored locator with the live element. expected_role is checked against the stored role. expected_value and expected_desc are not compared to live text. Outcomes are confirmed, not_completed, or outcome_unknown.",
  "inputSchema": {
    "type": "object",
    "properties": {
      "ref": {
        "type": "string",
        "description": "Element reference ID (e.g. '@s1:e2')."
      },
      "expected_role": {
        "type": "string",
        "description": "Optional role checked against the stored locator role, not a fresh accessibility read."
      },
      "expected_value": {
        "type": "string",
        "description": "Optional. Not compared to the live value. When it is set, a missing locator is not_completed instead of confirmed absent."
      },
      "expected_desc": {
        "type": "string",
        "description": "Optional. Not compared to the live description."
      },
      "session_id": {
        "type": "string",
        "description": "Session identifier (default 'default')."
      }
    },
    "required": [
      "ref"
    ],
    "additionalProperties": false
  },
  "readOnlyHint": true,
  "destructiveHint": false
}
```

## Example

### Call

Check that `@s1:e2` is still an AXButton.

```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "method": "tools/call",
  "params": {
    "name": "desktop_verify_state",
    "arguments": {
      "ref": "@s1:e2",
      "expected_role": "AXButton",
      "session_id": "default"
    }
  }
}
```

Text body:

```json
{
  "command": "verify_state",
  "data": {
    "duration_ms": 3.5,
    "message": "Element '@s1:e2' state confirmed: live and verified.",
    "outcome": "confirmed",
    "target_ref_id": "@s1:e2",
    "verified_state": {
      "role": "AXButton",
      "status": "live"
    }
  },
  "ok": true
}
```

## Result fields

- `outcome` is `confirmed`, `not_completed`, or `outcome_unknown`.
- A role mismatch returns `not_completed` and a message that names the expected role and the locator role.
- A driver error returns `outcome_unknown`. `duration_ms` is measured. The number above is a sample.
- `isError` is false for all three outcomes. The outcome field carries the check.
