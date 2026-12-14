# desktop_diff_snapshots

LaconIQ Corridor calls `desktop_diff_snapshots` on the `laconiq-corridor` server.

The server captures a fresh snapshot, then compares it with the previous snapshot for that app in this process.

Send each object as one JSON-RPC line on stdin. The blocks below are formatted for reading. The server writes each result object into `result.content[0].text` with sorted keys.

## Schema

This object is the registry entry. `tools/list` returns it with the other tools. Key order inside `properties` can vary.

```json
{
  "name": "desktop_diff_snapshots",
  "description": "Capture a snapshot and compare it with the previous snapshot of that app in this process. Reports added, removed, and modified elements. The first capture has no prior snapshot.",
  "inputSchema": {
    "type": "object",
    "properties": {
      "app": {
        "type": "string",
        "description": "Target application Name, PID, or bundle ID."
      },
      "session_id": {
        "type": "string",
        "description": "Session identifier (default 'default')."
      }
    },
    "required": [
      "app"
    ],
    "additionalProperties": false
  },
  "readOnlyHint": true,
  "destructiveHint": false
}
```

## Example

### Call

Diff TextEdit after an earlier snapshot of that app in this process.

```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "method": "tools/call",
  "params": {
    "name": "desktop_diff_snapshots",
    "arguments": {
      "app": "TextEdit",
      "session_id": "default"
    }
  }
}
```

Text body:

```json
{
  "command": "diff_snapshots",
  "data": {
    "added_elements": [
      {
        "actions": [],
        "children": [],
        "is_enabled": true,
        "is_focused": false,
        "ref_id": "@s2:e9",
        "role": "AXStaticText",
        "title": "Edited"
      }
    ],
    "base_snapshot_id": "s1",
    "modified_elements": [
      {
        "changes": {
          "value": {
            "from": "Hello",
            "to": "Hello world"
          }
        },
        "refId": "@s2:e4",
        "role": "AXTextArea"
      }
    ],
    "removed_ref_ids": [
      "@s1:e7"
    ],
    "summary": "Diff between snapshot 's1' and 's2': +1 added, -1 removed, ~1 modified.",
    "target_snapshot_id": "s2"
  },
  "ok": true
}
```

## Result fields

- The first call for an app returns empty `added_elements`, `removed_ref_ids`, and `modified_elements`, an empty `base_snapshot_id`, and a summary that the first snapshot was stored.
- Added elements use the snapshot tree field names. A modified element uses `refId` and `role`, with `changes` keyed by attribute.
- `isError` is false.
