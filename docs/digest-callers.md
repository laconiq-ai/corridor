# Digest callers

People read **LaconIQ Corridor**.

`DigestEngine.sha256` in [`Sources/LaconiqCore/Persistence/ApprovalStore.swift`](../Sources/LaconiqCore/Persistence/ApprovalStore.swift) takes one `String` and returns 64 lowercase hex characters. This page lists every Swift call of that function. The declaration at `sha256(_:)` is the definition. Five call sites pass it a string. The calls stay as they are. This tree has no test target and no test source that calls the function.

The hex encoding is in [Digest hex](digest-hex.md).

## `ApprovalTicket.computeTargetDigest(locator:)`

`ApprovalTicket.computeTargetDigest` passes `locator.canonicalTargetString` to `DigestEngine.sha256` and returns that hex string. The call runs for every locator.

`ElementLocator.canonicalTargetString` in [`Sources/LaconiqCore/Driver/DriverTypes.swift`](../Sources/LaconiqCore/Driver/DriverTypes.swift) joins seven fields with `|`:

```text
bundleId|windowId|path|role|subrole|identifier|titleHash
```

A nil `bundleId`, `windowId`, `subrole`, `identifier`, or `titleHash` is an empty field. The separators stay. `path` is `pathIndices` written as decimal integers and joined with `/`. An empty path is an empty field.

Three methods call `computeTargetDigest`.

`ApprovalStore.createTicket` stores the result as `targetDigest` on the new ticket. It hashes the locator argument, then stores `locator.withExpiresAt(...)`. The comment on `withExpiresAt` says the target digest ignores `expiresAt`. The shorter `createTicket` overloads on `ApprovalStore` and `ApprovalStoreProtocol` forward to this method.

`ApprovalStore.consumeTicket` hashes `ticket.locator` again while the ticket file is locked. A mismatch with the stored `targetDigest` writes the ticket as invalidated and throws `ApprovalError.tamperedTargetDigest`.

`DesktopService.executeTicket` hashes `consumedTicket.locator` after `consumeTicket` returns. When the stored `targetDigest` is non-empty and the new hex differs, it invalidates the ticket and throws `ServiceError.tamperedTargetDigest`.

`DesktopService.createApprovalTicket` calls `approvalStore.createTicket` with the full argument list. These methods call `createApprovalTicket` when `configuration.requireApprovalForMutations` is true:

- `click`, with arguments `refId` and `headed`
- `setValue`, with arguments `refId` and `value`
- `focus`, with argument `refId`
- `type`, with arguments `refId`, `text`, and `clearExisting`
- `press`, with arguments `combo`, `app`, and `windowId`

`CLIRunner.execute` also calls `approvalStore.createTicket` for the `type` command when the service value is a `DesktopService`, no approval ticket id was passed, and `requireApprovalForMutations` is true. That call uses the overload whose last parameter is `sessionId`, so `callerId` and `spaceId` stay nil. It returns before `service.type`.

`executeTicket` runs from `CLIRunner.execute` for `click`, `type`, `set-value`, and `press` when an approval ticket id is present. `MCPServerEngine.dispatchToolExecution` calls it for `desktop_click`, `desktop_type`, `desktop_set_value`, `desktop_focus`, and `desktop_press` when an approval ticket id is present. `DesktopServiceProtocol.executeTicket(ticketId:)` forwards to the same method with the expected action, ref, arguments, session, caller, and space left nil. This tree has no call of that one-argument form.

The `focus` command calls `service.focus` and has no ticket id of its own. A focus that requires approval reaches `computeTargetDigest` through `createApprovalTicket`.

Ticket field names are in [Digests](digests.md).

## `ApprovalTicket.computeArgumentsDigest(_:)`

`ApprovalTicket.computeArgumentsDigest` takes a `[String: String]`. An empty map returns `""` and leaves `DigestEngine.sha256` uncalled. A map with at least one pair sorts the keys in Swift string order, writes each pair as `key=value` with `arguments[key] ?? ""`, joins the pairs with `&`, and returns `DigestEngine.sha256` of that string.

Four sites call it.

`ApprovalStore.createTicket` stores the result as `argumentsDigest`. The digest uses the `arguments` parameter. The method then adds `createdAtIso`, `createdPid`, and `sessionId` to metadata, and adds `callerId` and `spaceId` when those values were passed. Those added metadata keys stay outside the digest. The same `createApprovalTicket` methods and the CLI `type` path listed above reach this call.

`AuditEmitter.emit` calls it when the `arguments` dictionary is present and non-empty. That call happens before the audit file is opened. `scrubArgumentsToSafeStrings` copies every key and replaces each value with a log-safe string first. The hex string is the `argumentsDigest` later passed to `computeEventHash` when the file open and lock succeed. A nil or empty argument map stores nil and skips `computeArgumentsDigest`.

`DesktopService.executeTicket` calls it on `expectedArguments` when that dictionary was passed, before the ticket is consumed. An empty expected map returns `""` and leaves `DigestEngine.sha256` uncalled. The comparison that follows throws `ServiceError.tamperedArgumentsDigest` when the stored `argumentsDigest` is non-empty and differs from the computed string, including when the computed string is `""`. A stored `""` skips that comparison.

`DesktopService.executeTicket` calls it again after consume, on the map from `extractArgumentsDictionary`. The same non-empty comparison applies. A mismatch invalidates the ticket.

`extractArgumentsDictionary` rebuilds the map from the stored ticket:

- `click`: `refId`, and `headed` when that metadata key is present
- `set-value`: `refId`, and `value` when that metadata key is present
- `focus`: `refId`
- `type`: `refId`, and `text` and `clearExisting` when those metadata keys are present
- `press`: `combo`, `app`, and `windowId` when those metadata keys are present
- any other action: an empty map, which returns `""` from `computeArgumentsDigest`

`MCPServerEngine.handleToolsCall` is the caller of `AuditEmitter.emit`. It emits `tool.requested` before dispatch, `tool.completed` after a successful tool, and `tool.failed` when the broker gate denies the tool, when another filter rejects it, or when dispatch throws. Each of those emits calls `computeArgumentsDigest` when the tool argument map is non-empty. After the audit file is opened and locked, the same `emit` calls `computeEventHash`.

## `AuditEvent.computeEventHash`

`AuditEvent.computeEventHash` in [`Sources/LaconiqCore/Governance/AuditEmitter.swift`](../Sources/LaconiqCore/Governance/AuditEmitter.swift) builds one string and returns `DigestEngine.sha256` of it. The pieces are joined by `|`, in this order:

`eventId`, `sequenceNumber`, `eventType.rawValue`, `timestampIso`, `tenantId`, `spaceId`, `conversationId`, `turnId`, `runId`, `agentId`, `correlationId`, `toolName`, `action`, `targetDigest` or `""`, `argumentsDigest` or `""`, `outcome`, `errorCode` or `""`, `previousEventHash`.

Two methods call it.

`AuditEmitter.emit` stores the result as `eventHash` on the `audit.jsonl` line. `previousEventHash` is the previous line's `eventHash`, or `AuditEvent.genesisHash` when the file has no prior event. `genesisHash` is 64 zeros.

`AuditEmitter.verifyAuditLogIntegrity` recomputes the hash for each decoded line and compares it with the stored `eventHash`. A mismatch returns invalid, and the reason starts with `Tampered eventHash at line`. `AuditEmitterProtocol` requires the method. The method body on `AuditEmitter` is the other Swift text for that name. Nothing else calls it, so this recompute runs when a caller of `verifyAuditLogIntegrity` appears.

The audit line is in [Audit hash](audit-hash.md).

## `BrokerContext.brokerId`

`BrokerContext.brokerId` in [`Sources/LaconiqCore/Governance/BrokerContext.swift`](../Sources/LaconiqCore/Governance/BrokerContext.swift) builds this string:

```text
spaceId|conversationId|turnId|runId|correlationId|fencingToken
```

It passes that string to `DigestEngine.sha256` and returns `String(fullDigest.prefix(32))`, the first 32 hex characters.

The property is computed. It is absent from the stored fields. The only Swift text for `brokerId` is this property. Nothing else reads it, so the call runs when a reader of `brokerId` appears.

## `DesktopService.press`

`DesktopService.press` in [`Sources/LaconiqCore/Service/DesktopService.swift`](../Sources/LaconiqCore/Service/DesktopService.swift) calls `DigestEngine.sha256(resolvedApp.name)` when `configuration.requireApprovalForMutations` is true. The hex string is the `titleHash` of a synthetic `ElementLocator`.

The call sits after the combo parses, after a destructive combo is refused, after an empty `app` is refused, after a launch with typing disabled is refused, after `driver.resolveApplication` returns, and after a requested window is found. A failure at any of those steps returns before the hash.

The locator sets `refId` to `@press:` plus the resolved pid, `targetPid` to that pid, `bundleId` and `processStartTime` from the resolved app, `pathIndices` to `[]`, `role` to `AXApplication`, and `identifier` to `keyCombo.rawString`. `windowId` is the matched window id when a non-empty window id was passed and found. Otherwise it is the `windowId` argument, which may be nil or `""`. `subrole` stays nil, so that field of the canonical string is empty. `rootKind` follows the initializer: `.window` when `windowId` is non-nil, and `.application` when it is nil. `rootKind` stays outside `canonicalTargetString`.

On macOS, `AppResolver.resolveApplication` sets `name` to `localizedName`, or `Unknown` when `localizedName` is nil. The mock driver copies `name` from its app record through `toResolvedApp`.

`press` then calls `createApprovalTicket` with arguments `combo`, `app`, and `windowId` (`""` when the argument was nil). That call reaches `computeTargetDigest` and, because the argument map is non-empty, `computeArgumentsDigest`. An approval press therefore hashes the application name, the canonical locator string, and the argument string.

When approval is off, `press` returns `.executed` from `driver.performPress` and does not call `DigestEngine.sha256`.

`executeTicket` builds a `ResolvedApp` for a stored press with `name` set to `""` and then calls `driver.performPress`. That construction does not call `DigestEngine.sha256`. The hashes on that resume are the `computeTargetDigest` and `computeArgumentsDigest` calls earlier in `executeTicket`.

Two sites call the four-argument `press`, both with `sessionId: nil`, and both only when no approval ticket id was passed:

- `CLIRunner.execute`, for the `press` command
- `MCPServerEngine.dispatchToolExecution`, for `desktop_press`

`DesktopServiceProtocol` in [`Sources/LaconiqCore/Service/ServiceTypes.swift`](../Sources/LaconiqCore/Service/ServiceTypes.swift) adds `press(combo:app:)`, which calls the four-argument `press` with a nil window id and a nil session id. This tree has no call of that two-argument form.

The press `titleHash` is in [Title hash](title-hash.md).
