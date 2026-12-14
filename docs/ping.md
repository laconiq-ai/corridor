# Ping

LaconIQ Corridor answers MCP `ping` from `handlePing` in `Sources/LaconiqCore/Protocol/MCPServerEngine.swift`. The result is an empty object.

## Request

`MCPServerEngine.run` reads standard input until a read returns empty. Each `0x0A` ends one message. A trailing `0x0D` on that line is removed. An empty line is skipped.

`processMessage` takes one JSON object. `handlePing` runs when `jsonrpc` is the string `2.0`, `method` is the string `ping`, and the object includes an `id` key.

`handlePing` receives that id and nothing else. `params` stays unread when it is missing, when it is an object, and when it is any other JSON value. Every other key on the object stays unread.

`ping` is answered while the server state is still `uninitialized`. `initialize` is the other method answered in that state. Any different method in that state returns `-32002` with the message `Server not initialized: 'initialize' must precede tool requests`. After `initialize`, the same `ping` request returns the same empty result. `handlePing` leaves the state unchanged.

`extractId` chooses the id that is written back:

| Request `id` | Written `id` |
| --- | --- |
| string | that string |
| number | `NSNumber.int64Value` of that number |
| `null` | `null` |
| `true` | `1` |
| `false` | `0` |
| array or object | `null` |

`int64Value` drops the fraction toward zero. The request id `1.9` is written back as `1`. The request id `-1.9` is written back as `-1`.

A `ping` object with no `id` key is a notification. `handleNotification` absorbs it on the default branch. Standard output gains no bytes. Standard error gains one line:

`[LACONIQ_MCP] [<timestamp>] Absorbed notification: ping`

The timestamp comes from `ISO8601DateFormatter`.

## Response

`handlePing` returns `encodeDictionaryResponse` with that id and `result` set to `[:]`. `JSONSerialization` encodes the envelope with sorted keys and no added space. `run` writes those bytes to standard output, then one `0x0A`.

The object on that line has three keys:

| Key | Value |
| --- | --- |
| `id` | the id from the table above |
| `jsonrpc` | `2.0` |
| `result` | `{}` |

The response carries no `error` key. This path writes nothing on standard error.

```json
{"jsonrpc":"2.0","id":1,"method":"ping"}
```

```json
{"id":1,"jsonrpc":"2.0","result":{}}
```

A string id is echoed, and a `params` object stays off the response:

```json
{"jsonrpc":"2.0","id":"abc","method":"ping","params":{"any":"value"}}
```

```json
{"id":"abc","jsonrpc":"2.0","result":{}}
```

## Other messages

`processMessage` answers these lines before `handlePing`.

A line that `JSONSerialization` cannot read as a JSON object returns `-32700`, message `Parse error: Invalid JSON`. That response sets `id` to JSON null.

An object whose `jsonrpc` is not the string `2.0`, or whose `method` is not a string, returns `-32600`, message `Invalid Request: Malformed JSON-RPC 2.0 envelope`. The id is whatever `extractId` produced. When the object has no `id` key, the encoded response leaves `id` out.

Any other method string returns `-32601`, message `Method not found: '<method>'`. The match for this page is the exact string `ping`. `Ping` returns `-32601` with message `Method not found: 'Ping'`.

Those three responses are `JSONRPCResponse` values from `JSONEncoder` in `encodeResponse`. `run` writes that JSON, then `0x0A`, on standard output.
