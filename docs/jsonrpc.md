# The jsonrpc field

LaconIQ Corridor accepts an MCP message when `jsonrpc` is the string `2.0`. In `MCPServerEngine.processMessage`, a missing `jsonrpc`, or any other value, returns code `-32600` and the message `Invalid Request: Malformed JSON-RPC 2.0 envelope`.

The server splits standard input on line feeds, drops one trailing carriage return, and skips an empty line. Each remaining line is one message. `processMessage` parses that line with `JSONSerialization`.

## The string `2.0`

On a JSON object, the guard requires `jsonrpc` to pass `as? String` and to equal `2.0`. The same guard requires `method` to be a string. The method switch runs only after both succeed.

`jsonrpc` fails that guard in each of these cases:

- The object has no `jsonrpc` key.
- The value is a number, a boolean, `null`, an array, or an object. `JSONSerialization` yields an `NSNumber` for a number written as `2.0`, so `as? String` fails.
- The value is a string other than `2.0`, such as `2`, `1.0`, `2.0 ` with a trailing space, or `""`.

A missing `method`, or a `method` that is not a string, takes this same return. That includes an object whose `jsonrpc` is already `2.0`.

## The object that comes back

`processMessage` calls `extractId` on that object and returns `encodeResponse` of `JSONRPCResponse(id:error:)` with `JSONRPCError.invalidRequest`. This runs before notification handling and before the method switch. The server state stays as it was. An object with no `id` still produces this response on standard output.

`JSONRPCResponse` sets these fields:

| Field | JSON |
| --- | --- |
| `jsonrpc` | the string `2.0` |
| `id` | the extracted id, or omitted when the object has no `id` key |
| `result` | omitted |
| `error.code` | `-32600` |
| `error.message` | `Invalid Request: Malformed JSON-RPC 2.0 envelope` |
| `error.data` | omitted |

`encodeResponse` uses `JSONEncoder()` with no `outputFormatting`. A nil `id`, a nil `result`, and a nil `data` are omitted. `.sortedKeys` stays off, and key order is left to that encoder. The bytes are compact, with no space around `:` or `,`.

One process can encode a missing `id` as:

```json
{"jsonrpc":"2.0","error":{"code":-32600,"message":"Invalid Request: Malformed JSON-RPC 2.0 envelope"}}
```

Another process can place `jsonrpc`, `error`, `code`, and `message` in a different order. The code and the message stay as written above.

`run` passes those bytes to `writeStdoutFrame`, which writes them and then one line feed (`0x0A`). When encoding throws, `processMessage` returns nil and `run` writes nothing on standard output for that line.

### Id copied into the error

`extractId` reads the `id` key of the same object.

- No `id` key: the encoded object omits `id`.
- A string, including an empty string: that string is the response `id`.
- A JSON number: the response `id` is `NSNumber.int64Value`. A fraction is dropped, so `1.9` becomes `1` and `-1.9` becomes `-1`. `9223372036854775807` stays `9223372036854775807`. `9223372036854775808` becomes `-9223372036854775808`.
- A JSON boolean is an `NSNumber` on this path. `true` becomes `1`. `false` becomes `0`.
- `null`, an array, an object, or any other JSON value: the response `id` is `null`.

## A line that is not a JSON object

When `JSONSerialization` does not produce one JSON object, `processMessage` returns `JSONRPCResponse(id: .null, error: .parseError)` and leaves `jsonrpc` unread. The code is `-32700`. The message is `Parse error: Invalid JSON`. The id in that response is `null`. A JSON array, string, number, boolean, or `null` takes this path, and so does a line that is not JSON.

Client launch is in [Clients](clients.md).
