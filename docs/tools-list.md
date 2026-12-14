# Tool list

`tools/list` is how a client asks LaconIQ Corridor which MCP tools it can call. The answer is `ToolRegistry.allTools` in `Sources/LaconiqCore/Protocol/ToolRegistry.swift`, encoded by `handleToolsList` in `Sources/LaconiqCore/Protocol/MCPServerEngine.swift`.

The registry holds seventeen tools. The `mcp` command starts with no broker file, so the response lists all seventeen, in registry order. When `LACONIQ_MCP_BROKER_CONTEXT` points at a broker file, the list keeps only names that file allows, still in registry order. An engaged kill switch, or a per-turn call budget that is already spent, rejects every name, and `tools` is an empty array.

## Call

Send a JSON-RPC 2.0 request whose method is `tools/list`. The handler uses the request id and skips params. `initialize` has to have completed first. Before that, the reply is JSON-RPC error `-32002`, message `Server not initialized: 'initialize' must precede tool requests`.

A message with no id is a notification. The server writes nothing back.

## Reply

The server writes one JSON object and a line feed on standard output. On success, dictionary keys are sorted at every level. The example below is broken across lines so it can be read. The process writes that object on a single line.

```json
{
  "id": 1,
  "jsonrpc": "2.0",
  "result": {
    "tools": []
  }
}
```

`id` is the request id: a string, a number, or null. `result` has one field, `tools`, an array of tool entries. That array is the whole list in one reply.

If the registry cannot be encoded, the reply is JSON-RPC error `-32603`, message `Internal error: Failed to serialize tools registry`.

## A tool entry

Each element of `tools` is an object. The registry fills five fields. Field names stay in camel case.

- `name` is a string. Every name in the registry starts with `desktop_`.
- `description` is a string.
- `inputSchema` is an object, described below.
- `readOnlyHint` is a boolean.
- `destructiveHint` is a boolean.

The tool type also has `idempotentHint` and `openWorldHint`. The registry leaves both unset, and unset optional fields are omitted. `readOnlyHint` and `destructiveHint` sit on the tool object, next to `name`.

`desktop_status` takes no arguments:

```json
{
  "description": "Show platform, CPU architecture, OS version, and whether accessibility control is trusted.",
  "destructiveHint": false,
  "inputSchema": {
    "additionalProperties": false,
    "properties": {},
    "required": [],
    "type": "object"
  },
  "name": "desktop_status",
  "readOnlyHint": true
}
```

## inputSchema

`type` is `object`. `additionalProperties` is false. `required` is the array of argument names the call must include. It is `[]` when the tool has no required arguments. `properties` maps each argument name to an object with `type` and `description`.

A property `type` in this registry is `string`, `boolean`, or `integer`. The property type can also carry `minimum`, `maximum`, `default`, and `enum`. The registry sets `minimum` and `maximum` on two `desktop_snapshot` arguments, `max_depth` and `max_elements`. It leaves `default` and `enum` unset, so those keys are omitted.

The arguments for each tool are in [Tools](tools.md).

## The seventeen tools

Registry order. The two hint columns are the booleans on the entry. The last column is the `required` array.

| Tool | Read-only | Destructive | Required |
| --- | --- | --- | --- |
| `desktop_status` | true | false | none |
| `desktop_permissions` | true | false | none |
| `desktop_list_apps` | true | false | none |
| `desktop_list_windows` | true | false | none |
| `desktop_snapshot` | true | false | `app` |
| `desktop_click` | false | true | `ref` |
| `desktop_type` | false | true | `ref`, `text` |
| `desktop_set_value` | false | true | `ref`, `value` |
| `desktop_press` | false | true | `combo`, `app` |
| `desktop_focus` | false | false | `ref` |
| `desktop_reject_ticket` | false | false | `ticket_id` |
| `desktop_get_ticket` | true | false | `ticket_id` |
| `desktop_diff_snapshots` | true | false | `app` |
| `desktop_find_elements` | true | false | `app` |
| `desktop_verify_state` | true | false | `ref` |
| `desktop_session_status` | true | false | none |
| `desktop_human_takeover` | false | false | `action` |
