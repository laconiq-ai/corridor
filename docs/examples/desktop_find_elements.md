# desktop_find_elements

LaconIQ Corridor calls `desktop_find_elements` on the `laconiq-corridor` server.

`app` is required. `text` is applied to title and description together, so a hit has both. `limit` defaults to 25. The server snapshots the app, then filters that tree.

Send each object as one JSON-RPC line on stdin. The blocks below are formatted for reading. The server writes each result object into `result.content[0].text` with sorted keys.

## Schema

This object is the registry entry. `tools/list` returns it with the other tools. Key order inside `properties` can vary.

```json
{
  "name": "desktop_find_elements",
  "description": "Capture a snapshot and return elements that match every filter that is set. A text filter must appear in both the title and the description. The response is the matches, not the whole tree.",
  "inputSchema": {
    "type": "object",
    "properties": {
      "app": {
        "type": "string",
        "description": "Target application Name, PID, or bundle ID."
      },
      "role": {
        "type": "string",
        "description": "Optional role filter (e.g. 'AXButton', 'AXTextArea', 'button')."
      },
      "text": {
        "type": "string",
        "description": "Optional case-insensitive text. When set, both the title and the description must contain it."
      },
      "value": {
        "type": "string",
        "description": "Optional case-insensitive text match in element value."
      },
      "identifier": {
        "type": "string",
        "description": "Optional element accessibility identifier."
      },
      "limit": {
        "type": "integer",
        "description": "Maximum number of results to return (default: 25)."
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

Find Save buttons in TextEdit. `data` is an array.

```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "method": "tools/call",
  "params": {
    "name": "desktop_find_elements",
    "arguments": {
      "app": "TextEdit",
      "role": "AXButton",
      "text": "Save",
      "limit": 25,
      "session_id": "default"
    }
  }
}
```

Text body:

```json
{
  "command": "find_elements",
  "data": [
    {
      "bounds": {
        "height": 28,
        "width": 72,
        "x": 120,
        "y": 80
      },
      "description": "Save the current document",
      "match_score": 0.8,
      "reason": "Matched: role 'AXButton', title, desc",
      "ref_id": "@s1:e2",
      "role": "AXButton",
      "title": "Save"
    }
  ],
  "ok": true
}
```

## Result fields

- A role match scores 0.2. An exact title match scores 0.4. A description match scores 0.2. The reason string lists what matched.
- Empty title, description, value, and bounds fields are omitted.
- `isError` is false.
