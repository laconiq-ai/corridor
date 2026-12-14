# Fencing token

LaconIQ Corridor stores the broker fencing token as `BrokerContext.fencingToken`, a `String`.

## Where it is created

`BrokerContext.parse(data:)` reads the token from the broker context JSON.

A string at `fencingToken` or `fencing_token` is kept as that string. A number at either key is kept with `NSNumber.stringValue`. `parse` passes the string to `BrokerContext.init`, and the initializer assigns `self.fencingToken`.

`loadFromFile` reads the file named by `LACONIQ_MCP_BROKER_CONTEXT` and calls `parse`. `loadFromEnvironment` uses the process environment. `corridor mcp` and `corridor --mcp` call `loadFromEnvironment` when that variable is set and non-empty.

JSON with no string and no number at those keys throws `BrokerError.brokerUnavailable`. The reason is `Context JSON missing required fencing_token`.

`BrokerContext.init` also stores a string the caller passes in. The initializer assigns that argument to `self.fencingToken`.

## What it is copied into

`admission` copies the string under the key `fencing_token`.

`AuditEmitter.emit` copies `context?.fencingToken` onto `AuditEvent.fencingToken`. With no context, that field is nil.

`brokerId` puts the string in the digest input `spaceId|conversationId|turnId|runId|correlationId|fencingToken`. The id is the first 32 hexadecimal characters of the SHA-256 digest.

`fencingTokenInt` is `Int64(fencingToken)`. A non-integer string yields nil.

`writeContextFile` encodes the `BrokerContext` with sorted, pretty-printed keys. The JSON key on that file is `fencingToken`.

## Which responses include it

`emit` returns the `AuditEvent`. It also appends one JSON line to the audit file. The default file is `audit.jsonl` in the storage directory `laconiq-corridor-<uid>` under `TMPDIR`. The line uses sorted keys and includes `fencingToken` when the event has a token. A nil token is absent from that object. `computeEventHash` leaves the token out of the hash input.

`MCPServerEngine.handleToolsCall` passes its `brokerContext` into `emit` for `tool.requested`, `tool.completed`, and `tool.failed`. Those audit lines carry the token when a broker context was loaded.

`initialize` returns the handshake, `ping` returns an empty object, `tools/list` returns the tool list, and `tools/call` returns the tool text payload. Those result objects have no `fencingToken` field. `handleToolsCall` discards the `AuditEvent` returned by `emit`. `JSONRPCResponse` and `RedactedTicketResponse` have no fencing field.

`admission` keeps the copy above. No handler in `MCPServerEngine` sends that dictionary.
