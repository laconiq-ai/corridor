# Audit hash

People read **LaconIQ Corridor**.

`AuditEvent.computeEventHash` in `Sources/LaconiqCore/Governance/AuditEmitter.swift` is the audit line hash. `AuditEmitter.emit` stores the result on the `audit.jsonl` line as `eventHash`. The input is one canonical string. `DigestEngine.sha256` hashes the UTF-8 bytes of that string and returns 64 lowercase hexadecimal characters.

## Canonical fields

The string joins these fields with `|`, in this order. The names are the `computeEventHash` parameters and the `AuditEvent` properties. `AuditEvent` encodes those property names as the JSON keys. `eventType` contributes its raw value.

1. `eventId`
2. `sequenceNumber`
3. `eventType`
4. `timestampIso`
5. `tenantId`
6. `spaceId`
7. `conversationId`
8. `turnId`
9. `runId`
10. `agentId`
11. `correlationId`
12. `toolName`
13. `action`
14. `targetDigest`
15. `argumentsDigest`
16. `outcome`
17. `errorCode`
18. `previousEventHash`

`sequenceNumber` is the decimal text of the `UInt64`. A nil `targetDigest`, `argumentsDigest`, or `errorCode` is an empty field. The join inserts `|` with the field text unchanged, so a `|` already inside a value stays inside that value.

`eventType` raw values are `tool.requested`, `tool.approved`, `tool.completed`, and `tool.failed`.

## Values that enter the hash

`eventId` is `UUID().uuidString`. `timestampIso` is the default string from `ISO8601DateFormatter`.

When `BrokerContext` is absent, the context fields are:

- `tenantId`: `system_operator`
- `spaceId`: `operator_space`
- `conversationId`: `operator_session`
- `turnId`: `0`
- `runId`: `0`
- `agentId`: `operator`
- `correlationId`: the same string as `eventId`

When a context is present, those seven fields are `tenantId`, `spaceId`, `conversationId`, `turnId`, `runId`, `agentId`, and `correlationId` from that context.

`toolName`, `action`, `targetDigest`, `outcome`, and `errorCode` are the values passed to `emit`. `argumentsDigest` is `ApprovalTicket.computeArgumentsDigest` of the scrubbed argument strings when the argument map is non-empty. An empty or missing argument map leaves `argumentsDigest` nil, and the canonical string records that as an empty field.

## Fields stored beside the hash

The line also stores `timestamp`, `fencingToken`, `refId`, `executionTimeMs`, and `sanitizedSummary`. `computeEventHash` has no parameter for them. `eventHash` is the digest of this line. The canonical string for that same line ends at `previousEventHash`.

## Chain

The first line uses `previousEventHash` equal to `AuditEvent.genesisHash`: 64 `0` characters. `emit` uses that value when the audit file is empty.

Every following line chains to the previous line. `emit` reads the previous line's `eventHash` and stores that digest as the new line's `previousEventHash`. The new `eventHash` covers that field, because `previousEventHash` is the last canonical field.

`verifyAuditLogIntegrity` walks the non-empty lines in order. It starts from `AuditEvent.genesisHash`. A line matches when `previousEventHash` equals that expected digest, `sequenceNumber` equals the line index (the first line is `0`), and `eventHash` equals `computeEventHash` for the fields above. The next expected digest is that line's `eventHash`.

`emit` takes the previous `eventHash` from the last decoded line in the final 4096 bytes of the file. When that tail contains a decoded line, the new line chains to it. When the file is empty, or that tail has no decoded line, the new line uses the genesis value and sequence `0`.
