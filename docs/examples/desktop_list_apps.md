# desktop_list_apps

LaconIQ Corridor calls `desktop_list_apps` on the `laconiq-corridor` server.

The call takes no arguments. Each app includes pid, name, bundle id, and whether it is active or hidden.

Send each object as one JSON-RPC line on stdin. The blocks below are formatted for reading. The server writes each result object into `result.content[0].text` with sorted keys.

## Schema

This object is the registry entry. `tools/list` returns it with the other tools. Key order inside `properties` can vary.

```json
{
  "name": "desktop_list_apps",
  "description": "List running applications that have a localized name, with PID, bundle ID, the active flag, and the hidden flag.",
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
    "name": "desktop_list_apps",
    "arguments": {}
  }
}
```

Text body:

```json
{
  "command": "list_apps",
  "data": {
    "apps": [
      {
        "bundleId": "com.apple.TextEdit",
        "isActive": true,
        "isHidden": false,
        "name": "TextEdit",
        "pid": 412
      }
    ]
  },
  "ok": true
}
```

## Result fields

- The array holds every running graphical app. The row above is one sample entry. `isError` is false.
