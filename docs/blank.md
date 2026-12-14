# Empty and whitespace-only lines

LaconIQ Corridor reads MCP messages as lines on standard input. `MCPServerEngine.run` leaves an empty line unread by the parser. A finished line that still contains only whitespace is parsed, the parse fails, and the server writes one JSON-RPC parse error to standard output.

## Cutting the line

`run` appends each standard-input chunk to a buffer. A line ends at a line feed (`0x0A`). The line is the bytes before that line feed. Those bytes, and the line feed, come out of the buffer together.

When the last byte of the line is a carriage return (`0x0D`), `run` drops that one byte. A space (`0x20`), a tab (`0x09`), a second carriage return, and every other byte stay in the line. The next test is `lineData.isEmpty`.

## An empty line

Zero bytes left means an empty line. A line that is only a line feed is empty. A line that is a carriage return followed by a line feed is empty too: the carriage return is the byte that gets dropped, and nothing remains.

`run` takes `continue`. The loop looks for the next line feed still in the buffer. With none left, it reads the next chunk. The empty line is never passed to `processMessage`. The server writes nothing for it on standard output, and it writes no diagnostic for it on standard error. Server state stays as it was. Lines that follow it in the same chunk are still handled.

## A whitespace-only line

Any byte that remains makes the line a message. Spaces and tabs remain. A carriage return remains when it was not the single trailing byte just dropped. `run` passes those bytes to `processMessage` as they stand.

`processMessage` calls `JSONSerialization.jsonObject(with:)` with no reading options. The line has to be one JSON value, and that value has to cast to a JSON object. A line of only whitespace has no JSON value, so `jsonObject` throws. The `try?` drops that error. `processMessage` returns `encodeResponse` of `JSONRPCResponse(id: .null, error: .parseError)`.

`JSONRPCError.parseError` is code `-32700` and message `Parse error: Invalid JSON`. The response id is JSON `null`, because the call passes `JSONRPCId.null`. `result` is nil. `error.data` is nil. `JSONRPCResponse` sets `jsonrpc` to the string `2.0`.

`encodeResponse` uses `JSONEncoder()` with no `outputFormatting`. Nil `result` and nil `error.data` are omitted. `.sortedKeys` is off, so key order is left to that encoder. The bytes are compact, with no space around `:` or `,`.

One process can encode the object as:

```json
{"jsonrpc":"2.0","error":{"message":"Parse error: Invalid JSON","code":-32700},"id":null}
```

Another process can place `jsonrpc`, `id`, `error`, `code`, and `message` in a different order. The code stays `-32700`. The message stays `Parse error: Invalid JSON`. The id stays `null`.

`run` passes those bytes to `writeStdoutFrame`. That writes the JSON bytes to standard output, then one line feed (`0x0A`). This is the same frame written for any other line that is not valid JSON. Server state stays as it was, and `run` reads the next line.

When encoding throws, `encodeResponse` returns nil. `run` then writes nothing on standard output for that line.

Whitespace with no line feed yet stays in the buffer. Those bytes wait until a line feed finishes the line.
