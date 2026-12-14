# Audit line

People read **LaconIQ Corridor**.

`AuditEmitter.emit` in `Sources/LaconiqCore/Governance/AuditEmitter.swift` appends one JSON line to `audit.jsonl`. The default file is `$TMPDIR/laconiq-corridor-<uid>/audit.jsonl`. When `TMPDIR` is unset, that directory is under `/tmp`. `<uid>` is the numeric user id of the process.

## Encoding

The line is UTF-8. `JSONEncoder` encodes one `AuditEvent` with `outputFormatting` set to `[.sortedKeys]`. `emit` appends a single line feed, byte `0x0A`, after those bytes. The encoder writes a compact object, with no spaces around `:` or `,`, and with no trailing newline.

`/` is written as `\/`. A newline inside a string is written as `\n`. Non-ASCII characters stay UTF-8. Optional properties are left out when the value is nil. A whole-number `Double` is written without a decimal point. `sequenceNumber` is a JSON number. The first event uses `0`.

`timestamp` is seconds since 1970 as a JSON number, including a fraction when the value has one. `timestampIso` comes from `ISO8601DateFormatter()` with its default internet date-time. That string is UTC, ends in `Z`, and has no fractional second. A time of `1763000000.5` is the number `1763000000.5` and the string `2025-11-13T02:13:20Z`.

`eventType` is the `AuditEventType` raw value.

## Key order

Keys that are present come out in this sequence. `[.sortedKeys]` also sorts the keys inside `sanitizedSummary`.

1. `action`
2. `agentId`
3. `argumentsDigest`
4. `conversationId`
5. `correlationId`
6. `errorCode`
7. `eventHash`
8. `eventId`
9. `eventType`
10. `executionTimeMs`
11. `fencingToken`
12. `outcome`
13. `previousEventHash`
14. `refId`
15. `runId`
16. `sanitizedSummary`
17. `sequenceNumber`
18. `spaceId`
19. `targetDigest`
20. `tenantId`
21. `timestamp`
22. `timestampIso`
23. `toolName`
24. `turnId`

These keys are omitted while nil:

- `argumentsDigest`
- `errorCode`
- `executionTimeMs`
- `fencingToken`
- `refId`
- `sanitizedSummary`
- `targetDigest`

The other seventeen keys are always written. The names are the `AuditEvent` property names. `AuditEvent` uses those names as the JSON keys.

`argumentsDigest` is written when the argument map is non-empty. `sanitizedSummary` is written when that map, or a caller summary, leaves a non-empty record. `tool.requested` passes a nil `executionTimeMs`, so that key is absent on a request line. A denied call writes `executionTimeMs` as `0` and writes `errorCode`.

## Event names

`MCPServerEngine.handleToolsCall` is the caller of `emit`. The names it writes are:

- `tool.requested`, before the tool runs, with outcome `requested`
- `tool.completed`, after a successful run, with outcome `completed`
- `tool.failed`, when a broker gate denies the call, when the tool is outside the allowlist, or when execution throws

A denial uses outcome `denied`. A thrown execution uses outcome `failed`.

`AuditEventType` also defines `tool.approved`. The lines written by `handleToolsCall` use `tool.requested`, `tool.completed`, and `tool.failed`.
