# Request ids

LaconIQ Corridor reads one JSON value per line in `MCPServerEngine.processMessage`. Once that line is a JSON-RPC 2.0 envelope, an `id` key selects a request method and a missing `id` key selects a notification method. A request writes one JSON object on standard output, then a line feed. A notification writes a diagnostic on standard error and writes nothing on standard output.

The server splits standard input on line feeds, drops one trailing carriage return, and skips an empty line. Each remaining line is its own message.

## How an id is read

The presence of the key decides the path. `extractId` then keeps the value that a request echoes.

- A string is echoed as that string, including an empty string.
- A JSON number is echoed as `NSNumber.int64Value`. A fraction is dropped, so `1.9` is echoed as `1` and `-1.9` as `-1`. `9223372036854775807` is echoed as itself. `9223372036854775808` is echoed as `-9223372036854775808`.
- A JSON boolean is an `NSNumber` on this path. `true` is echoed as `1`. `false` is echoed as `0`.
- `null`, an array, an object, or any other JSON value is echoed as `null`.

An `id` of `null` is a request. The response includes `"id": null`.

Success results are encoded with sorted keys, so the line has `id`, `jsonrpc`, and `result`. A ping with id `7` answers:

```json
{"id":7,"jsonrpc":"2.0","result":{}}
```

JSON-RPC errors are encoded with `JSONEncoder`. When `extractId` returned a value, the object includes that `id`, and a null id is JSON `null`. When the invalid-request path has no `id` key, `id` is omitted. `error` has `code` and `message`. `result` is omitted. `data` is omitted when the error has none. If encoding throws, that line writes nothing on standard output.

## Lines that never reach a method

If the line is not one JSON object, the server writes a parse error and leaves every method uncalled. The id in that response is `null`. Code `-32700`. Message: `Parse error: Invalid JSON`. A JSON array, string, number, boolean, or `null` takes this path, and so does a line with two JSON values. An `id` sitting in text that failed this parse is discarded with the line.

If the value is an object, `jsonrpc` must be the string `2.0` and `method` must be a string. Any other object writes an invalid-request error and leaves every method uncalled. Code `-32600`. Message: `Invalid Request: Malformed JSON-RPC 2.0 envelope`. An `id` on that object is echoed with the rules above. An object with no `id` key still gets this error, and the encoded object omits `id`. This check runs before notification handling, so a missing `jsonrpc` or a non-string `method` is answered when `id` is absent.

Method names match as exact strings.

## State comes from two different methods

The server starts `uninitialized`.

`initialize` with an `id` sets the state to `initializing` before it encodes the result. `notifications/initialized` or `initialized` with no `id` sets the state to `initialized`.

While the state is `uninitialized`, `initialize` and `ping` continue into their handlers. Every other request writes code `-32002` and message `Server not initialized: 'initialize' must precede tool requests`. The id is echoed, and that method's handler stays uncalled. `initializing` and `initialized` both pass this gate, so `tools/list` and `tools/call` run after an `initialize` request has set `initializing`, including before the initialized notification arrives.

## initialize

With an `id`, the server sets the state to `initializing` and writes a result with that id. The result includes `protocolVersion`, `capabilities`, `serverInfo`, and `instructions`. A requested `protocolVersion` of `2025-06-18` or `2024-11-05` is kept. Any other requested version that compares greater than or equal to `2025-06-18` negotiates `2025-06-18`. Every remaining case, including a missing `params` object or a missing `protocolVersion`, negotiates `2024-11-05`. A later `initialize` with an `id` sets the state to `initializing` again and writes a new result.

With no `id`, this handler does not run. The state stays as it was. Standard error records `Absorbed notification: initialize`. Standard output stays empty.

## ping

With an `id`, the server writes a result that is an empty object and echoes that id. The state stays as it was. `ping` is accepted while the server is `uninitialized`.

With no `id`, this handler does not run. Standard error records `Absorbed notification: ping`. Standard output stays empty.

## tools/list

With an `id`, while `uninitialized`, the server writes `-32002` and does not read the registry.

With an `id`, once the state is `initializing` or `initialized`, the server writes a result whose `tools` value is `ToolRegistry.allTools`, filtered when a tool filter is installed. The id is echoed. If that registry cannot be serialized, the server writes `-32603` and message `Internal error: Failed to serialize tools registry`.

With no `id`, the registry is not read. Standard error records `Absorbed notification: tools/list`. Standard output stays empty.

## tools/call

With an `id`, while `uninitialized`, the server writes `-32002` and does not call a tool.

With an `id`, once the state is `initializing` or `initialized`, `params` must be an object with a string `name`. A missing object, a missing `name`, or a non-string `name` writes `-32602` and message `Invalid params: Missing required 'name' field in tools/call`. The id is echoed.

A string `name` is canonicalized before dispatch. A name that already starts with `desktop_` is kept. Any other name gains that prefix, and hyphens in the remainder become underscores, so `click` and `set-value` select `desktop_click` and `desktop_set_value`.

The server then applies the broker gate when the filter is a `BrokerAllowlistGate`, or the plain allowlist check when another filter is installed. A denial emits `toolFailed` when an audit emitter is installed, ignores an error from that emit, and writes a tool result with `isError` true and the same id. On an allowed call, an installed emitter must record `tool.requested` before dispatch. A throw from that write returns an `isError` result and leaves the tool uncalled. The dispatch case then runs. When an emitter is installed, a returned payload is followed by `tool.completed`. A throw from that write returns an `isError` result with this id in place of the action payload. Otherwise a returned payload becomes a tool result with `isError` false, and a thrown service error becomes a tool result with `isError` true. Both echo the request id. If the payload cannot be serialized, the server writes `-32603` and message `Internal error: Failed to serialize tool payload`.

A tool result is still a JSON-RPC result. `result.content` holds one text entry, and `result.isError` is true or false. The text is the payload JSON with sorted keys.

With no `id`, none of that runs. No allowlist check, no audit write, and no dispatch. Standard error records `Absorbed notification: tools/call`. Standard output stays empty.

The names below are the cases in `dispatchToolExecution`. They run only after the `tools/call` checks in this section. The same name on a `tools/call` with no `id` is the absorbed notification above.

`desktop_approve_ticket` is a dispatch case. It is not one of the seventeen names `tools/list` publishes.

| Canonical name | With an id, after the `tools/call` checks | With no id |
| --- | --- | --- |
| `desktop_status` | Calls `service.status()` and returns that payload with this id. A thrown error returns an `isError` result with this id. | Not called. |
| `desktop_permissions` | Calls `service.permissions(promptIfNeeded:)` and returns that payload with this id. A thrown error returns an `isError` result with this id. | Not called. |
| `desktop_list_apps` | Calls `service.listApplications()` and returns that payload with this id. A thrown error returns an `isError` result with this id. | Not called. |
| `desktop_list_windows` | Calls `service.listWindows()` and returns that payload with this id. A thrown error returns an `isError` result with this id. | Not called. |
| `desktop_snapshot` | Calls `service.snapshot(...)` and returns that payload with this id. A missing `app`, or any other throw, returns an `isError` result with this id. | Not called. |
| `desktop_click` | Calls `service.executeTicket(...)` when `approval_ticket` is present, otherwise `service.click(...)`. An executed action, an `approval_required` payload, and a thrown error all return a tool result with this id. | Not called. |
| `desktop_type` | Calls `service.executeTicket(...)` when `approval_ticket` is present, otherwise `service.type(...)`. An executed action, an `approval_required` payload, and a thrown error all return a tool result with this id. | Not called. |
| `desktop_set_value` | Calls `service.executeTicket(...)` when `approval_ticket` is present, otherwise `service.setValue(...)`. An executed action, an `approval_required` payload, and a thrown error all return a tool result with this id. | Not called. |
| `desktop_press` | Calls `service.executeTicket(...)` when `approval_ticket` is present, otherwise `service.press(...)`. An executed action, an `approval_required` payload, and a thrown error all return a tool result with this id. | Not called. |
| `desktop_focus` | Calls `service.executeTicket(...)` when `approval_ticket` is present, otherwise `service.focus(...)`. An executed action, an `approval_required` payload, and a thrown error all return a tool result with this id. | Not called. |
| `desktop_approve_ticket` | Throws `unsupportedOperation` immediately. The catch path returns an `isError` result with this id. The server does not approve a ticket on this call. | Not called. |
| `desktop_reject_ticket` | Calls `service.rejectTicket(...)` and returns that payload with this id. A thrown error returns an `isError` result with this id. | Not called. |
| `desktop_get_ticket` | Calls `service.getTicket(...)` and returns the redacted ticket with this id. A missing ticket or other throw returns an `isError` result with this id. | Not called. |
| `desktop_diff_snapshots` | Calls `service.snapshot(...)`. When that snapshot has a `diff`, the result is that diff. When `diff` is missing, the result is the first-snapshot payload. A thrown error returns an `isError` result. Every one of those responses echoes this id. | Not called. |
| `desktop_find_elements` | Calls `service.snapshot(...)`, then `service.queryElements(...)`, and returns that payload with this id. A thrown error returns an `isError` result with this id. | Not called. |
| `desktop_verify_state` | Calls `service.verifyState(...)` and returns that payload with this id. A thrown error returns an `isError` result with this id. | Not called. |
| `desktop_session_status` | Calls `service.getSessionControlStatus(sessionId:)` and returns that payload with this id. A thrown error returns an `isError` result with this id. | Not called. |
| `desktop_human_takeover` | Calls `service.initiateTakeover(...)` when `action` lowercases to `initiate` or `takeover`, and `service.releaseTakeover(...)` when it lowercases to `release`. A missing `action`, or any other action, throws. Success and failure both return a tool result with this id. | Not called. |
| Any other canonical name | Throws `unsupportedOperation` for that name. The catch path returns an `isError` result with this id. | Not called. |

## notifications/initialized

With an `id`, this string is a request method. While `uninitialized`, the server writes `-32002` and leaves the state unchanged. Once the state is `initializing` or `initialized`, the server writes `-32601` and message `Method not found: 'notifications/initialized'`. The state stays as it was. This request does not mark the server initialized.

With no `id`, the server writes `Received initialized notification. Server is active.` on standard error and sets the state to `initialized`. It ignores `params`. It does this even when `initialize` has never run. Standard output stays empty.

## initialized

With an `id`, the uninitialized gate writes `-32002`, and a later state writes `-32601` with message `Method not found: 'initialized'`. The state stays as it was.

With no `id`, this string shares the `notifications/initialized` branch. The server logs the same initialized line, sets the state to `initialized`, ignores `params`, and writes nothing on standard output.

## notifications/cancelled

With an `id`, the uninitialized gate writes `-32002`, and a later state writes `-32601` with message `Method not found: 'notifications/cancelled'`. The state stays as it was. No call is cancelled.

With no `id`, the server writes `Request cancellation received.` on standard error. It ignores `params`, including any id inside `params`. The state stays as it was. The engine finishes one line before it reads the next, and this branch only logs, so the log is the whole effect. Standard output stays empty.

## $/cancelRequest

With an `id`, the uninitialized gate writes `-32002`, and a later state writes `-32601` with message `Method not found: '$/cancelRequest'`. The state stays as it was. No call is cancelled.

With no `id`, this string shares the `notifications/cancelled` branch. The server logs `Request cancellation received.`, ignores `params`, leaves the state unchanged, and writes nothing on standard output.

## Any other method

With an `id`, while `uninitialized`, the server writes `-32002`. Once the state is `initializing` or `initialized`, the server writes `-32601` and message `Method not found: '<method>'`, with that method string inside the quotes. The state stays as it was.

With no `id`, the server writes `Absorbed notification: <method>` on standard error, leaves the state unchanged, and writes nothing on standard output. `initialize`, `ping`, `tools/list`, and `tools/call` take this branch when they arrive without an `id`.

Diagnostic lines use `[LACONIQ_MCP] [<ISO 8601 timestamp>] <message>` on standard error. The startup line and the end-of-input line use that same prefix. They are not responses to a method.

Client launch is in [Clients](clients.md). Tool arguments are in [MCP tools](tools.md).
