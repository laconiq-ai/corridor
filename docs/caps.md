# Caps

LaconIQ Corridor applies the bounds below. A Swift constant name is the source of that bound. A number with no constant is the literal at the check.

## Snapshot depth

`SnapshotOptions.maxDepthCap` is 50. Building `SnapshotOptions` clamps `maxDepth` to a value from 1 through 50. `AXElementReader` clamps to `SnapshotOptions.maxDepthCap` again before it walks. A node deeper than that depth is omitted. A node at that depth is kept, and the walk stops there. A request above 50 is walked at 50. The `desktop_snapshot` schema maximum is the same constant. When depth is omitted, the command and `desktop_snapshot` ask for 12, and that 12 still sits under the cap.

## Find results

With no limit, find returns at most 25 matches, the highest-scoring ones. `DesktopService.queryElements` uses `criteria.maxResults ?? 25` and keeps that many. `desktop_find_elements` uses 25 when `limit` is absent, then passes that number as `maxResults`. The command does the same when `--limit` is omitted. The 25 is inline in `queryElements` and in the MCP find handler. A supplied limit is the count that is kept. The find schema default is 25, and the schema leaves `limit` unbounded.

## Ticket window

`CorridorIdentity.expiryWindow` is 900 seconds, which is 15 minutes. `ApprovalStore` creates a ticket with `expiresAt` set to now plus `defaultTTL`, and that default is `expiryWindow`. A pending ticket past `expiresAt` is expired. `ElementLocator` defaults `expiresAt` to now plus `expiryWindow`. `ReferenceStoreConfiguration.default` sets `defaultTTL` to `expiryWindow`, and a save sets the session `expiresAt` to now plus that TTL. `SessionLockManager` uses the same default for a lock. The command and the MCP launch build those stores with these defaults.

## Audit strings

An audit string is stored as written when its key is on the verbatim list, the text is at most 256 characters, and the text contains neither `UIElementNode` nor `"children":`. Any other string is stored as `[REDACTED]`. The length checks are the literal `256` in `AuditEmitter.safeLogValue` and `AuditEmitter.sanitizeSummaryValue`.

## Snapshot text

`SnapshotOptions` defaults `maxStringLength` to 256. `AXElementReader.truncate` keeps the first `maxStringLength` characters of the title, description, identifier, and value. The initializer keeps a requested length of at least 1, including a length above 256. The command and `desktop_snapshot` omit this argument, so those captures use 256. This cut is separate from the audit literal above.

## Snapshot elements

`SnapshotOptions` defaults `maxElementCount` to 1000. `AXElementReader` stops the walk once that many elements are kept. The initializer keeps a requested count of at least 1, including a count above 1000. `desktop_snapshot` passes `max_elements` or 1000, and it forwards a larger integer as given. The tool schema lists 1000 as the maximum. The command omits the count, so a command snapshot stops at 1000.

## Locators in a session

`ReferenceStoreConfiguration.maxLocatorsPerSession` defaults to 500. `ReferenceStore.save` drops the oldest locators until the session count fits that property. The configuration initializer clamps the property from 1 through 1000, so a store built by hand keeps at most 1000. The command and the MCP launch use `ReferenceStoreConfiguration.default`, which is 500. The 500 and the 1000 are inline on that initializer.

## Identifiers

`ReferenceStore.validateSessionId` rejects a session id longer than 64 characters. `ApprovalStore.validateTicketId` rejects a ticket id longer than 64 characters. Both checks are inline. Each id must be letters, numbers, hyphens, or underscores. A snapshot checks the session id before it captures.

## Windows

On macOS, `AppResolver.listWindows` keeps windows on layer 0 whose width and height are each at least 10 points. The 10 is inline. The `desktop_list_windows` description states that same size.

## Accessibility wait

`AXElementReader` and `MacOSAccessibilityDriver` set the accessibility messaging timeout to 2.0 seconds with `AXUIElementSetMessagingTimeout`. The 2.0 is inline.

## Broker turn

When `LACONIQ_MCP_BROKER_CONTEXT` names a broker file, `EffectivePolicy.perTurnCallBudget` defaults to 32 and is at least 1. `BrokerAllowlistGate` denies the next call once `callsMade` reaches that budget. A budget written in the file replaces 32. The MCP launch applies this only when that variable is set. `BrokerContext.isValidCanonicalUUID` requires length 36. Conversation, turn, run, and correlation ids in that file have to pass the check, and so does a capability id when the file includes one.

## Mock driver

`MockAccessibilityDriver` stops its walk when depth passes `options.maxDepth`. Options built with `SnapshotOptions` already hold a depth of at most `maxDepthCap`. The mock walk follows depth. Element count and string length stay as the fixture wrote them.
