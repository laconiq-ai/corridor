# Invalid JSON on standard input

LaconIQ Corridor reads MCP messages as lines on standard input. When a line is not valid JSON, the MCP server writes one JSON-RPC error to standard output and then one line feed. The error code is `-32700`. The error message is `Parse error: Invalid JSON`.

## The line

`MCPServerEngine.run` reads standard input in chunks and splits on a line feed (`0x0A`). When the last byte of that slice is a carriage return (`0x0D`), it drops that byte. The bytes left are the line passed to `processMessage`.

An empty line is skipped, and the server writes nothing for it. Input that reaches end of file with no line feed stays in the buffer. That unfinished text is not parsed, and it gets no response.

## The write

`processMessage` passes the line to `JSONSerialization.jsonObject(with:)`. The call sets no reading options, so the whole line has to be one JSON value, and a fragment is rejected. The value also has to cast to a JSON object.

When the line is not valid JSON, `jsonObject` throws. The `try?` drops that error. `processMessage` returns `encodeResponse` of `JSONRPCResponse(id: .null, error: .parseError)`. `JSONRPCError.parseError` is the code and the message above. The response id is JSON `null`, because the call passes `JSONRPCId.null`. `result` is nil. `error.data` is nil.

`JSONRPCResponse` sets `jsonrpc` to the string `2.0`. `encodeResponse` uses `JSONEncoder()` with no `outputFormatting`. Nil `result` and nil `error.data` are omitted. `.sortedKeys` is off, so key order is left to that encoder. The bytes are compact, with no space around `:` or `,`.

One process can encode the object as:

```json
{"jsonrpc":"2.0","error":{"message":"Parse error: Invalid JSON","code":-32700},"id":null}
```

Another process can place `jsonrpc`, `id`, `error`, `code`, and `message` in a different order. The code stays `-32700`. The message stays `Parse error: Invalid JSON`. The id stays `null`.

`run` passes those bytes to `writeStdoutFrame`, which writes them to standard output and then one line feed (`0x0A`). The parse failure writes that frame only. Server state stays as it was, and `run` reads the next line.

When encoding throws, `encodeResponse` returns nil. `run` then writes nothing on standard output for that line.

## JSON that is not an object

The same response is written when `jsonObject` returns a value that is not a JSON object. A JSON array takes this path. A JSON string, number, boolean, or `null` is a fragment, so `jsonObject` rejects it and this path runs too. A JSON object continues to the `jsonrpc` check.
