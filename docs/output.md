# Output

LaconIQ Corridor prints JSON on standard output for version and for a completed tool call.

## Version

The executable `laconiq-corridor` prints one object when an argument is `version`, `--version`, or `-v`. The `corridor` symlink calls that same executable. The process exits 0. Keys are sorted, the object is pretty-printed, and a newline follows it.

`ok` is true. `command` is `version`. `data` has these fields:

- `handshake` is `laconiq-corridor 1.3.2`.
- `version` is `1.3.2`.
- `name` is `LaconIQ Corridor`.
- `package` is `laconiq-corridor`.
- `command` is `corridor`.
- `app_id` is `com.laconiq.corridor`.
- `page` is `https://corridor.laconiq.ai`, with the slashes escaped in the printed JSON.

```json
{
  "command" : "version",
  "data" : {
    "app_id" : "com.laconiq.corridor",
    "command" : "corridor",
    "handshake" : "laconiq-corridor 1.3.2",
    "name" : "LaconIQ Corridor",
    "package" : "laconiq-corridor",
    "page" : "https:\/\/corridor.laconiq.ai",
    "version" : "1.3.2"
  },
  "ok" : true
}
```

## Tool result

`laconiq-corridor mcp`, and the same executable with `--mcp`, writes a completed `tools/call` as one JSON line and a following line feed. Keys are sorted. The line is compact.

`jsonrpc` is `2.0`. `id` is the request id, printed as a string, a number, or null. `result.isError` is false. `result.content` holds one object. In that object, `type` is `text` and `text` is a JSON string. Sorted, the object's keys are `text`, then `type`.

The string in `text` is an object with three fields. Sorted, the keys are `command`, `data`, and `ok`.

`ok` is true. `command` is `status`, `permissions`, `list_apps`, `list_windows`, `snapshot`, `click`, `type`, `set_value`, `press`, `focus`, `reject_ticket`, `get_ticket`, `diff_snapshots`, `find_elements`, `verify_state`, `session_status`, or `human_takeover`. `data` is the encoded result for that command. For `find_elements`, `data` is an array. For the other command names above, `data` is an object.

`list_apps` encodes `data` as an object whose `apps` field is the app list. With no apps, and a numeric request id of `1`, the line is:

```json
{"id":1,"jsonrpc":"2.0","result":{"content":[{"text":"{\"command\":\"list_apps\",\"data\":{\"apps\":[]},\"ok\":true}","type":"text"}],"isError":false}}
```

That `text` value parses as:

```json
{"command":"list_apps","data":{"apps":[]},"ok":true}
```
