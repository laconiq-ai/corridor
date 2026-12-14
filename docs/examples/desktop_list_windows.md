# desktop_list_windows

LaconIQ Corridor calls `desktop_list_windows` on the `laconiq-corridor` server.

The call takes no arguments. Window ids look like `w-` plus the window number. Bounds are x, y, width, and height.

Send each object as one JSON-RPC line on stdin. The blocks below are formatted for reading. The server writes each result object into `result.content[0].text` with sorted keys.

## Schema

This object is the registry entry. `tools/list` returns it with the other tools. Key order inside `properties` can vary.

```json
{
  "name": "desktop_list_windows",
  "description": "List on-screen windows at layer 0 that are at least 10 points wide and tall, with title, owner name, PID, and bounds.",
  "inputSchema": {
    "type": "object",
    "properties": {},
    "required": [],
    "additionalProperties": false
  },
  "readOnlyHint": true,
  "destructiveHint": false
}
```

## Example

### Call

No arguments.

```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "method": "tools/call",
  "params": {
    "name": "desktop_list_windows",
    "arguments": {}
  }
}
```

Text body:

```json
{
  "command": "list_windows",
  "data": {
    "windows": [
      {
        "appName": "TextEdit",
        "bounds": {
          "height": 720,
          "width": 640,
          "x": 80,
          "y": 60
        },
        "id": "w-1842",
        "isAccessible": true,
        "isFocused": false,
        "pid": 412,
        "title": "Untitled"
      }
    ]
  },
  "ok": true
}
```

## Result fields

- The array holds every visible on-screen window. The row above is one sample entry. `isError` is false.
