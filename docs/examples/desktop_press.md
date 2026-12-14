# desktop_press

LaconIQ Corridor calls `desktop_press` on the `laconiq-corridor` server.

The shortcut is bound to one app. `window` is matched to a window id from `desktop_list_windows`, such as `w-1842`. The sample copies with `cmd+c`. Quit and close shortcuts are rejected. The retry must send the same `combo`, `app`, and `window`.

Send each object as one JSON-RPC line on stdin. The blocks below are formatted for reading. The server writes each result object into `result.content[0].text` with sorted keys.

## Schema

This object is the registry entry. `tools/list` returns it with the other tools. Key order inside `properties` can vary.

```json
{
  "name": "desktop_press",
  "description": "Send one key combo to the named application. When window is set, that window must be focused. The combo is not sent to other apps. When approval is required, this returns a ticket instead of pressing.",
  "inputSchema": {
    "type": "object",
    "properties": {
      "combo": {
        "type": "string",
        "description": "Key shortcut combination (e.g. 'cmd+c', 'return', 'tab')."
      },
      "app": {
        "type": "string",
        "description": "Target application name or PID (required for keyboard targeting guardrails)."
      },
      "window": {
        "type": "string",
        "description": "Optional target window id. When set, that window must be the focused window in the named application."
      },
      "approval_ticket": {
        "type": "string",
        "description": "Pre-approved ticket ID if resuming an action that previously required approval."
      }
    },
    "required": [
      "combo",
      "app"
    ],
    "additionalProperties": false
  },
  "readOnlyHint": false,
  "destructiveHint": true
}
```

## Example

### Call 1

Copy in TextEdit. The press ref is synthetic: `@press:` plus the pid.

```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "method": "tools/call",
  "params": {
    "name": "desktop_press",
    "arguments": {
      "combo": "cmd+c",
      "app": "TextEdit",
      "window": "w-1842"
    }
  }
}
```

Text body. `isError` is false, and `ok` is false:

```json
{
  "action": "press",
  "expiresAt": 1764520500,
  "expires_at": 1764520500,
  "instructions": "A person runs 'corridor approve 3f8b1c60-2a47-4e19-8d55-9c0a6e7b4f21' in a terminal, then retries the same action with approval_ticket.",
  "message": "Action 'press' requires approval before execution.",
  "ok": false,
  "refId": "@press:412",
  "ref_id": "@press:412",
  "status": "approval_required",
  "targetDigest": "1111111111111111111111111111111111111111111111111111111111111111",
  "target_digest": "1111111111111111111111111111111111111111111111111111111111111111",
  "ticketId": "3f8b1c60-2a47-4e19-8d55-9c0a6e7b4f21",
  "ticket_id": "3f8b1c60-2a47-4e19-8d55-9c0a6e7b4f21"
}
```

### Call 2

Retry after `corridor approve 3f8b1c60-2a47-4e19-8d55-9c0a6e7b4f21`. The retry repeats `combo`, `app`, and `window`.

```json
{
  "jsonrpc": "2.0",
  "id": 2,
  "method": "tools/call",
  "params": {
    "name": "desktop_press",
    "arguments": {
      "combo": "cmd+c",
      "app": "TextEdit",
      "window": "w-1842",
      "approval_ticket": "3f8b1c60-2a47-4e19-8d55-9c0a6e7b4f21"
    }
  }
}
```

Text body:

```json
{
  "command": "press",
  "data": {
    "action": "press",
    "durationMs": 0,
    "isRetryable": false,
    "message": "Dispatched key combination 'cmd+c' to target application 'TextEdit' (PID 412).",
    "metadata": {},
    "outcome": "acknowledged",
    "sideEffectState": "acknowledged"
  },
  "ok": true
}
```

## Result fields

- A completed press is `acknowledged`. `targetRefId` is omitted.
- The app must be frontmost before the keys are posted, and a named window must be the focused window of that app.
