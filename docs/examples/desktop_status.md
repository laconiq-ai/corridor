# desktop_status

LaconIQ Corridor calls `desktop_status` on the `laconiq-corridor` server.

The call takes no arguments. The server checks accessibility and returns platform, OS version, and architecture.

Send each object as one JSON-RPC line on stdin. The blocks below are formatted for reading. The server writes each result object into `result.content[0].text` with sorted keys.

## Schema

This object is the registry entry. `tools/list` returns it with the other tools. Key order inside `properties` can vary.

```json
{
  "name": "desktop_status",
  "description": "Show platform, CPU architecture, OS version, and whether accessibility control is trusted.",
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
    "name": "desktop_status",
    "arguments": {}
  }
}
```

Text body:

```json
{
  "command": "status",
  "data": {
    "architecture": "arm64",
    "canPrompt": false,
    "guidance": "Accessibility permissions granted.",
    "isGranted": true,
    "osVersion": "Version 15.1 (Build 24B83)",
    "platform": "macos",
    "state": "granted"
  },
  "ok": true
}
```

## Result fields

- The macOS driver sets `platform` to `macos` and `architecture` to `arm64`. `osVersion` is the operating-system version string. `state` is `granted`, `denied`, `not_determined`, or `unsupported`.
- `isError` is false.
