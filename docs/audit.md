# Audit events

LaconIQ Corridor appends one JSON object per line to `audit.jsonl`. `AuditEmitter.emit` builds an `AuditEvent`, encodes it, and writes that line. The default file is `$TMPDIR/laconiq-corridor-<uid>/audit.jsonl`. `<uid>` is the numeric user id of the process. When `TMPDIR` is unset, the directory is under `/tmp`.

The directory is mode `0700`, owned by that user, and a real directory. The file is mode `0600`, owned by that user, and a regular file. `emit` takes an exclusive lock, appends one line that ends in a line feed, and calls `fsync`. The encoder writes lexicographically sorted keys and leaves out a nil value, so an unset field is absent from the line.

## Event types

`eventType` is one of these raw values:

- `tool.requested`
- `tool.approved`
- `tool.completed`
- `tool.failed`

The MCP server writes `tool.requested` before a tool runs, `tool.completed` after a successful run, and `tool.failed` when a call is denied or the run throws. `tool.approved` is a defined raw value. The server passes `tool.requested`, `tool.completed`, and `tool.failed`.

## Fields on every line

- `eventId` is `UUID().uuidString`: uppercase hexadecimal digits with hyphens.
- `sequenceNumber` is a JSON number. The first line is `0`. Each later line is one more than the previous line's `sequenceNumber`.
- `eventType` is the raw value above.
- `timestamp` is a JSON number, Unix seconds from `Date().timeIntervalSince1970`.
- `timestampIso` is that same instant formatted by a new `ISO8601DateFormatter` with its default options.
- `tenantId`, `spaceId`, `conversationId`, `turnId`, `runId`, and `agentId` come from the broker context when `emit` receives one. With no context they are `system_operator`, `operator_space`, `operator_session`, `0`, `0`, and `operator`.
- `correlationId` is the context's `correlationId`, or this line's `eventId` when there is no context.
- `toolName` is the tool name passed to `emit`. The MCP server passes the canonical tool name.
- `action` is the action string passed to `emit`. The MCP server drops a leading `desktop_`, so `desktop_click` is stored as `click`. A name without that prefix is stored as given.
- `outcome` is the outcome string passed to `emit`. The MCP server uses `requested`, `completed`, `failed`, or `denied`. A denied call has `eventType` `tool.failed` and is written before any `tool.requested` line for that call.
- `previousEventHash` is the `eventHash` of the previous line. The first line uses 64 zeros.
- `eventHash` is the SHA-256 described below.

## Fields stored when a value is present

- `fencingToken` is the broker context's `fencingToken`. With no context the key is absent. `BrokerContext` also carries `capabilityId`, `runnerId`, `databaseUrl`, `version`, `effectivePolicy`, and `brokerId`. Those stay off the event.
- `refId` is the string passed to `emit`. The MCP server uses the argument `ref` when that value is a string, and otherwise `refId` when that value is a string.
- `targetDigest` is the string passed to `emit`. `AuditEmitter` stores that string as given. The MCP server uses the argument `targetDigest` when that value is a string, and otherwise `target_digest` when that value is a string.
- `argumentsDigest` is the scrubbed digest below. A missing or empty argument map leaves this key absent.
- `errorCode` is the string passed to `emit`. Requested and completed calls leave it absent. A broker-gate denial stores that gate's error code. An allowlist denial stores `TOOL_NOT_ALLOWLISTED`. A thrown run stores the mapped error code for that failure.
- `executionTimeMs` is a JSON number, milliseconds. A requested call leaves it absent. A denied call stores `0`. A completed or failed run stores the milliseconds since the start of that tools/call.
- `sanitizedSummary` is an object whose values are strings. An empty map leaves the key absent.

## Scrubbed digest

`argumentsDigest` on the audit line is its own field. `emit` computes it from the argument map after scrubbing, then stores the hex string beside `targetDigest`.

An approval ticket stores its own `argumentsDigest` from the argument map passed when the ticket is created. For type, that map includes `text`. For set-value, it includes `value`. The audit field is a separate digest: the same helper, `ApprovalTicket.computeArgumentsDigest`, run on the map after every value has been replaced by its scrubbed string.

A missing argument map, or an empty one, leaves `argumentsDigest` unset. `emit` skips `computeArgumentsDigest` in that case.

When the map has at least one pair, `scrubArgumentsToSafeStrings` turns every value into a string. The keys are kept. `computeArgumentsDigest` sorts those keys in Swift string order, writes each pair as `key=value`, joins the pairs with `&`, and returns `DigestEngine.sha256` of that UTF-8 string. The result is 64 lowercase hexadecimal characters. The original key spelling is kept. The sort discards the original key order.

The digest is taken from that scrubbed argument map. A caller-supplied summary can replace the displayed string for the same key afterward. That replacement leaves `argumentsDigest` unchanged.

### What the scrub writes

`safeLogValue` lowercases the key.

A key is sensitive when the lowercased name contains any of these substrings: `text`, `value`, `secret`, `token`, `password`, `passcode`, `credential`, `ssn`, `api_key`, `auth`, `private`, `title`, `desc`, `description`, `label`, `window`, `content`, `input`, `query`, `message`, `checkpoint`, `reason`. The stored value is `[REDACTED]`. A verbatim name that also contains one of those substrings is still `[REDACTED]`. `windowId` contains `window`, so the audit digest hashes `windowId=[REDACTED]`. A type argument named `text`, and a set-value argument named `value`, are hashed as `[REDACTED]` on the audit line.

For a key that is not sensitive:

- A boolean is `true` or `false`. A Core Foundation boolean boxed as `NSNumber` uses this rule.
- Any other `NSNumber` is kept when the lowercased key is in the verbatim list. The stored text is `stringValue`. Any other number is `[REDACTED]`.
- A string is kept when the lowercased key is in the verbatim list, `String.count` is at most 256, and the string contains neither `UIElementNode` nor `"children":`. Otherwise the string is `[REDACTED]`.

Any other value, including an array, a dictionary, and null, is `[REDACTED]`.

The verbatim list is an exact match on the lowercased key:

`ref`, `refid`, `session`, `session_id`, `sessionid`, `app`, `action`, `role`, `skeleton`, `headed`, `max_depth`, `maxdepth`, `max_elements`, `maxelements`, `limit`, `ticket_id`, `ticketid`, `approval_ticket`, `approvalticket`, `promptifneeded`, `clear`, `clearfirst`, `clearexisting`, `expected_role`, `expectedrole`, `operator_id`, `operatorid`, `combo`, `identifier`, `element_count`, `elementcount`, `status`, `outcome`, `error_code`, `errorcode`, `pid`.

A caller summary is already strings. `sanitizeSummaryValue` applies the sensitive-key rule, the screen-dump check, the verbatim-key check, and the 256-character limit. Scrubbed argument strings then fill keys the summary left empty.

On a completed `desktop_snapshot`, the MCP server builds that caller summary from `data` when `data` is an object. It sets `element_count` from `elementCount` or `element_count`, `max_depth` from `maxDepth` or `max_depth`, and `app` from `app`, each only when that value is present. Other completed tools pass no summary, so `sanitizedSummary` is the scrubbed arguments, and it is absent when the argument map is empty.

`ref` and `refId` are verbatim names, so a string of at most 256 characters with no screen dump stays in the summary. The event field `refId` holds the original string the server extracted. `targetDigest` and `target_digest` are outside the verbatim list, so those summary strings are `[REDACTED]`. The event field `targetDigest` holds the original string. A key whose lowercased name contains `token` is `[REDACTED]` in the summary. The event field `fencingToken` holds the context value.

## eventHash

`eventHash` is `DigestEngine.sha256` of one string. The pieces are joined by `|`, in this order:

```text
eventId|sequenceNumber|eventType|timestampIso|tenantId|spaceId|conversationId|turnId|runId|agentId|correlationId|toolName|action|targetDigest|argumentsDigest|outcome|errorCode|previousEventHash
```

`eventType` is the raw value. A nil `targetDigest`, `argumentsDigest`, or `errorCode` is an empty field. The `|` separators stay. `previousEventHash` on the first line is 64 zeros, `AuditEvent.genesisHash`.

These event fields sit outside that string: `timestamp`, `fencingToken`, `refId`, `executionTimeMs`, and `sanitizedSummary`.

`verifyAuditLogIntegrity` reads the file back. It requires `sequenceNumber` to equal the line index starting at `0`, each `previousEventHash` to equal the prior line's `eventHash`, and `eventHash` to match a fresh computation of that string.
