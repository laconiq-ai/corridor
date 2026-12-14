# Session lock calls

LaconIQ Corridor defines `SessionLockManager` in `Sources/LaconiqCore/Governance/SessionLockManager.swift`. This page lists every method on that type and the Swift call sites in this tree. A caller is a call in Swift.

## Called from outside the type

### `init(baseDirectory:defaultTTL:)`

`DesktopService.init` calls `SessionLockManager(baseDirectory:)` when its `sessionLockManager` argument is nil. That argument defaults to nil. The call passes `referenceStore.configuration.baseDirectory`. `defaultTTL` stays at its default, `CorridorIdentity.expiryWindow`.

Three sites build `DesktopService` and leave `sessionLockManager` unset, so each one runs this initializer:

- the top level of `Sources/laconiq-corridor/main.swift`
- `MCPServer.init` in `Sources/laconiq-corridor/MCPServer.swift`
- `CLIRunner.execute` in `Sources/LaconiqCore/CLI/CLIRunner.swift`

### `getStatus(sessionId:)`

`DesktopService` calls it from two methods.

`assertSessionNotUnderTakeover` calls it, then throws when `controlState` is `humanTakeover`. These methods call `assertSessionNotUnderTakeover`:

- `click`
- `setValue`
- `focus`
- `type`
- `press`
- `executeTicket`, when that call passes an expected action, an expected ref, a session id, a caller id, a space id, or expected arguments

`getSessionControlStatus` returns `getStatus`. `CLIRunner.dispatchCommand` calls `getSessionControlStatus` for the `session-status` command. `MCPServerEngine.dispatchToolExecution` calls it for the `desktop_session_status` tool.

### `initiateTakeover(sessionId:operatorId:reason:)`

`DesktopService.initiateTakeover` calls it and returns the record. `CLIRunner.dispatchCommand` calls `DesktopService.initiateTakeover` for the `takeover` command. `MCPServerEngine.dispatchToolExecution` calls it for `desktop_human_takeover` when `action` lowercases to `initiate` or `takeover`.

### `releaseTakeover(sessionId:checkpoint:)`

`DesktopService.releaseTakeover` calls it and returns the record. `CLIRunner.dispatchCommand` calls `DesktopService.releaseTakeover` for the `release-takeover` command. `MCPServerEngine.dispatchToolExecution` calls it for `desktop_human_takeover` when `action` lowercases to `release`.

## Called only from inside the type

### `lockFile(for:)`

This method is private. `getStatus`, `readUnlocked`, and `writeUnlocked` call it. Each call builds `session-lock-<sessionId>.json` under `baseDirectory`.

`getStatus` has callers outside the type, so a status read reaches `lockFile`.

### `readUnlocked(sessionId:)`

This method is private. `acquireLock` and `releaseLock` are its only callers. Both of those methods have no caller, so a command or a tool does not reach `readUnlocked`.

### `writeUnlocked(_:sessionId:)`

This method is private. `acquireLock`, `releaseLock`, `initiateTakeover`, and `releaseTakeover` call it. `initiateTakeover` and `releaseTakeover` have callers outside the type, so takeover and release of takeover both reach this write.

## No call site

### `acquireLock(sessionId:agentId:ttl:)`

The only Swift text for this name is the method in `SessionLockManager.swift`.

### `releaseLock(sessionId:agentId:)`

The only Swift text for this name is the method in `SessionLockManager.swift`.

This tree has no test sources that call `SessionLockManager`.
