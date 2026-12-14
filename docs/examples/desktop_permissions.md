# desktop_permissions

LaconIQ Corridor calls `desktop_permissions` on the `laconiq-corridor` server.

Set `promptIfNeeded` to true when a missing grant should raise the system accessibility prompt. Omit it and the server only checks.

Send each object as one JSON-RPC line on stdin. The blocks below are formatted for reading. The server writes each result object into `result.content[0].text` with sorted keys.

## Schema

This object is the registry entry. `tools/list` returns it with the other tools. Key order inside `properties` can vary.

```json
{
  "name": "desktop_permissions",
  "description": "Check whether accessibility control is trusted. promptIfNeeded defaults to false. Set it true to ask macOS to show the system prompt when control is not trusted.",
  "inputSchema": {
    "type": "object",
    "properties": {
      "promptIfNeeded": {
        "type": "boolean",
        "description": "If true and accessibility control is not trusted, ask macOS to show the system prompt. Defaults to false."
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

Raise the system prompt when access is missing. This sample is already granted.

```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "method": "tools/call",
  "params": {
    "name": "desktop_permissions",
    "arguments": {
      "promptIfNeeded": true
    }
  }
}
```

Text body:

```json
{
  "command": "permissions",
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

- When access is missing and `promptIfNeeded` is true, `state` is `denied`, `isGranted` is false, `canPrompt` is true, and `guidance` tells a person to turn the launching app on under System Settings, Privacy & Security, Accessibility.
- `isError` is false.
