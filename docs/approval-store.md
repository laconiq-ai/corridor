# Approval store

People read **LaconIQ Corridor**.

`DesktopService.init` is the only code that constructs `ApprovalStore`. The call is `try ApprovalStore()` in [`Sources/LaconiqCore/Service/DesktopService.swift`](../Sources/LaconiqCore/Service/DesktopService.swift). That call passes no arguments. `defaultTTL` stays on the parameter default, `CorridorIdentity.expiryWindow`, which is `900`.

## The constructor call

`DesktopService.init` takes `approvalStore` with a default of nil. A nil value assigns `try ApprovalStore()`. A provided value is stored on `self.approvalStore`.

```swift
public init(
    driver: PlatformAccessibilityDriver,
    referenceStore: ReferenceStore = ReferenceStore(),
    approvalStore: ApprovalStoreProtocol? = nil,
    sessionLockManager: SessionLockManager? = nil,
    configuration: DesktopServiceConfiguration = .default
) throws {
    self.driver = driver
    self.referenceStore = referenceStore
    if let store = approvalStore {
        self.approvalStore = store
    } else {
        self.approvalStore = try ApprovalStore()
    }
```

`ApprovalStore()` is the whole argument list. `baseDirectory` and `defaultTTL` both stay on their parameter defaults.

## The TTL that call stores

`ApprovalStore.init` is in [`Sources/LaconiqCore/Persistence/ApprovalStore.swift`](../Sources/LaconiqCore/Persistence/ApprovalStore.swift):

```swift
public init(baseDirectory: URL? = nil, defaultTTL: TimeInterval = CorridorIdentity.expiryWindow) throws {
    self.defaultTTL = max(0.0, defaultTTL)
```

`CorridorIdentity.expiryWindow` is in [`Sources/LaconiqCore/CorridorIdentity.swift`](../Sources/LaconiqCore/CorridorIdentity.swift). The constant is `900`. The comment on it says one lifetime for approval tickets and element locators: 15 minutes.

`max(0.0, 900)` is `900`. The store keeps that number on `defaultTTL`. `createTicket` sets `ticketExpiresAt` to `now + defaultTTL` and writes that number as `expiresAt`. With this construction the addend is `900`. The deadline that write stores is described in [Expiry](expiry.md).

## Callers that reach `ApprovalStore()`

Three `DesktopService(` calls appear in this tree. Each one passes `driver` and `configuration` and leaves `approvalStore` on its default, nil. Each one therefore runs `try ApprovalStore()` and keeps `defaultTTL` at `900`.

| Call | File | TTL argument on `ApprovalStore()` |
| --- | --- | --- |
| MCP branch of `main.swift` | `Sources/laconiq-corridor/main.swift` | parameter default `CorridorIdentity.expiryWindow` (`900`) |
| `CLIRunner.execute` | `Sources/LaconiqCore/CLI/CLIRunner.swift` | parameter default `CorridorIdentity.expiryWindow` (`900`) |
| `MCPServer.init(driver:)` | `Sources/laconiq-corridor/MCPServer.swift` | parameter default `CorridorIdentity.expiryWindow` (`900`) |

### MCP branch

When the arguments contain `--mcp`, or the first command word is `mcp`, [`Sources/laconiq-corridor/main.swift`](../Sources/laconiq-corridor/main.swift) builds the service:

```swift
let service = try DesktopService(
    driver: driver,
    configuration: DesktopServiceConfiguration(
        requireApprovalForMutations: true,
        allowPhysicalKeyboard: allowPhysicalKeyboard
    )
)
```

`approvalStore` stays nil. The constructed store is `ApprovalStore()`, and its TTL is `900`.

### Operator commands

The other branch of `main.swift` builds `CLIRunner(driver: driver)` and calls `execute`. `CLIRunner.init` defaults `service` to nil, so `serviceOverride` stays nil.

With `serviceOverride` nil, `execute` in [`Sources/LaconiqCore/CLI/CLIRunner.swift`](../Sources/LaconiqCore/CLI/CLIRunner.swift) builds:

```swift
service = try DesktopService(
    driver: driver,
    configuration: DesktopServiceConfiguration(
        requireApprovalForMutations: true,
        allowPhysicalKeyboard: allowPhysicalKeyboard,
        defaultSessionId: session
    )
)
```

`approvalStore` stays nil. The constructed store is `ApprovalStore()`, and its TTL is `900`.

A set `serviceOverride` keeps that service and skips this `DesktopService` call. The launch in `main.swift` passes a driver and leaves `service` nil, so the operator path constructs `ApprovalStore`.

### `MCPServer.init(driver:)`

[`Sources/laconiq-corridor/MCPServer.swift`](../Sources/laconiq-corridor/MCPServer.swift) builds:

```swift
let service = try DesktopService(
    driver: activeDriver,
    configuration: DesktopServiceConfiguration(
        requireApprovalForMutations: true,
        allowPhysicalKeyboard: true
    )
)
```

`approvalStore` stays nil. The constructed store is `ApprovalStore()`, and its TTL is `900`.

No file in this tree calls `MCPServer`. `MCPServer.init(service:)` is this assignment:

```swift
self.engine = MCPServerEngine(service: service)
```
