# desktop_snapshot

LaconIQ Corridor calls `desktop_snapshot` on the `laconiq-corridor` server.

`app` is the localized name, bundle id, or numeric pid. The sample uses the schema defaults: skeleton false, depth 12, and 1000 elements. Locators are stored on session `default`.

Send each object as one JSON-RPC line on stdin. The blocks below are formatted for reading. The server writes each result object into `result.content[0].text` with sorted keys.

## Schema

This object is the registry entry. `tools/list` returns it with the other tools. Key order inside `properties` can vary.

```json
{
  "name": "desktop_snapshot",
  "description": "Capture one application's accessibility tree, bounded by depth and element count, and store @ref IDs for the session.",
  "inputSchema": {
    "type": "object",
    "properties": {
      "app": {
        "type": "string",
        "description": "Application localized name, bundle ID, or numeric PID."
      },
      "skeleton": {
        "type": "boolean",
        "description": "If true, filter out non-actionable intermediate groups. Defaults to false."
      },
      "max_depth": {
        "type": "integer",
        "description": "Maximum tree depth to traverse (default 12, cap 50).",
        "minimum": 1,
        "maximum": 50
      },
      "max_elements": {
        "type": "integer",
        "description": "Maximum number of elements to capture (default 1000).",
        "minimum": 1,
        "maximum": 1000
      },
      "session_id": {
        "type": "string",
        "description": "Session identifier for persisting locators (default 'default')."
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

Capture TextEdit with the schema defaults. `diff` is omitted until a later snapshot of the same app exists in this process.

```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "method": "tools/call",
  "params": {
    "name": "desktop_snapshot",
    "arguments": {
      "app": "TextEdit",
      "skeleton": false,
      "max_depth": 12,
      "max_elements": 1000,
      "session_id": "default"
    }
  }
}
```

Text body:

```json
{
  "command": "snapshot",
  "data": {
    "app": "TextEdit",
    "element_count": 1,
    "pid": 412,
    "snapshot_id": "s1",
    "tree": {
      "actions": [
        "AXPress"
      ],
      "bounds": {
        "height": 28,
        "width": 72,
        "x": 120,
        "y": 80
      },
      "children": [],
      "description": "Save the current document",
      "identifier": "saveButton",
      "is_enabled": true,
      "is_focused": false,
      "ref_id": "@s1:e2",
      "role": "AXButton",
      "title": "Save"
    }
  },
  "ok": true
}
```

## Result fields

- Schema examples use refs such as `@s1:e2`. A macOS capture uses a snapshot id of `s` plus eight lowercase hex characters, and refs of the form `@<snapshot_id>:e<number>`.
- Depth must be from 1 through 50. Element count must be from 1 through 1000.
- `isError` is false.
