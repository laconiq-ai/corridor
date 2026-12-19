# Initialize

LaconIQ Corridor answers the MCP `initialize` request from `handleInitialize` in `Sources/LaconiqCore/Protocol/MCPServerEngine.swift`. The result has four fields: `protocolVersion`, `capabilities`, `serverInfo`, and `instructions`.

## Request

The method is `initialize`. The message includes an `id`. That id may be a string, a number, or null, and the response echoes it. A message with no `id` key is a notification. The server writes nothing back for it.

`params` is used only for `protocolVersion`, and only when that value is a string. Any other param is ignored. A missing `params` object, a `params` value that is not an object, or a `protocolVersion` that is not a string, counts as no requested version.

## Envelope

`encodeDictionaryResponse` writes one JSON object on standard output, then a line feed (`0x0A`). Keys are sorted at every level. `JSONSerialization` escapes each `/` in a string as `\/`. The object has three keys:

| Key | Value |
| --- | --- |
| `jsonrpc` | `2.0` |
| `id` | the request id |
| `result` | the four fields below |

A successful initialize response has no `error` key. The example is broken across lines so it can be read. The process writes the same object on one line. This example requests `2025-06-18`.

```json
{
  "id": 1,
  "jsonrpc": "2.0",
  "result": {
    "capabilities": {
      "tools": {
        "listChanged": false
      }
    },
    "instructions": "Handshake: laconiq-corridor 1.3.2. LaconIQ Corridor is a free local Mac accessibility MCP server. The command is corridor. Page: https:\/\/corridor.laconiq.ai. It starts with no account and no broker file. Typing is enabled. Use desktop_snapshot to capture element references (@ref IDs), and interact using desktop_click, desktop_type, desktop_set_value, desktop_press, or desktop_focus. Mutating actions require a human approval ticket. A person runs corridor approve <ticketId>, then the caller retries with approval_ticket. MCP tools cannot approve tickets; a person approves in the Permissions Dashboard or with corridor approve. Any program with shell access as this Mac user can do what that user can, so do not give agents unsupervised shell access if approvals matter. Destructive shortcuts stay blocked.",
    "protocolVersion": "2025-06-18",
    "serverInfo": {
      "name": "laconiq-corridor",
      "version": "1.3.2"
    }
  }
}
```

## protocolVersion

`protocolVersion` is a string. The handler keeps a list of two supported versions, `2025-06-18` and `2024-11-05`, and chooses the result in this order:

| Requested `protocolVersion` | Result |
| --- | --- |
| a string in that list | the requested string |
| any other string that is greater than or equal to `2025-06-18` | `2025-06-18` |
| omitted, not a string, or any remaining string | `2024-11-05` |

The comparison is Swift `String` order (`>=`). It compares code points. It does not parse the text as a version.

## capabilities

`capabilities` has one key, `tools`. `tools` has one key, `listChanged`. `listChanged` is the boolean `false`. No other capability is set.

## serverInfo

`serverInfo` has two strings, both from `Sources/LaconiqCore/CorridorIdentity.swift`.

| Field | Constant | Value |
| --- | --- | --- |
| `name` | `CorridorIdentity.packageId` | `laconiq-corridor` |
| `version` | `CorridorIdentity.version` | `1.3.2` |

## instructions

`instructions` is one string. The handler fills it from `CorridorIdentity.handshake`, `displayName`, `command`, and `page`.

`handshake` is the package id, a space, and the version: `laconiq-corridor 1.3.2`. `displayName` is LaconIQ Corridor. `command` is `corridor`. `page` is `https://corridor.laconiq.ai`. On the wire that page is written `https:\/\/corridor.laconiq.ai`.

The field value, before slash escaping, is:

`Handshake: laconiq-corridor 1.3.2. LaconIQ Corridor is a free local Mac accessibility MCP server. The command is corridor. Page: https://corridor.laconiq.ai. It starts with no account and no broker file. Typing is enabled. Use desktop_snapshot to capture element references (@ref IDs), and interact using desktop_click, desktop_type, desktop_set_value, desktop_press, or desktop_focus. Mutating actions require a human approval ticket. A person runs corridor approve <ticketId>, then the caller retries with approval_ticket. MCP tools cannot approve tickets; a person approves in the Permissions Dashboard or with corridor approve. Any program with shell access as this Mac user can do what that user can, so do not give agents unsupervised shell access if approvals matter. Destructive shortcuts stay blocked.`

## State

The handler sets the server state to `initializing` before it builds this result. The result has no state field. A later `notifications/initialized` or `initialized` notification sets the state to `initialized` and writes nothing on standard output. Another `initialize` request sets the state back to `initializing` and returns this same result shape.
