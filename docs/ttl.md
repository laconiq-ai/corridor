# TTL fields

People read **LaconIQ Corridor**.

`DesktopServiceConfiguration` in `Sources/LaconiqCore/Service/ServiceTypes.swift` stores two TTL fields. Each one is a `TimeInterval` counted in seconds.

| Property | Comment on the property |
| --- | --- |
| `defaultApprovalTTL` | Default TTL for approval tickets in seconds (default: 15 minutes / 900s). |
| `defaultReferenceTTL` | Default TTL for reference store locators in seconds. Same 15-minute window as tickets. |

## Defaults

`CorridorIdentity.expiryWindow` in `Sources/LaconiqCore/CorridorIdentity.swift` is `900`. The comment on that constant says one lifetime for approval tickets and element locators: 15 minutes.

The initializer, `DesktopServiceConfiguration.default`, and `DesktopServiceConfiguration.agentPilot` each set both fields to that constant.

```swift
public init(
    requireApprovalForMutations: Bool = false,
    allowPhysicalKeyboard: Bool = false,
    defaultSessionId: String = "default",
    defaultApprovalTTL: TimeInterval = CorridorIdentity.expiryWindow,
    defaultReferenceTTL: TimeInterval = CorridorIdentity.expiryWindow
) {
    self.requireApprovalForMutations = requireApprovalForMutations
    self.allowPhysicalKeyboard = allowPhysicalKeyboard
    self.defaultSessionId = defaultSessionId
    self.defaultApprovalTTL = defaultApprovalTTL
    self.defaultReferenceTTL = defaultReferenceTTL
}
```

The two assignments store the arguments. An omitted argument stores `CorridorIdentity.expiryWindow`.

`DesktopServiceConfiguration.default` passes `requireApprovalForMutations: false`, `allowPhysicalKeyboard: false`, `defaultSessionId: "default"`, and both TTL fields as `CorridorIdentity.expiryWindow`.

`DesktopServiceConfiguration.agentPilot` passes `requireApprovalForMutations: true`, `allowPhysicalKeyboard: false`, `defaultSessionId: "default"`, and both TTL fields as `CorridorIdentity.expiryWindow`.

## Where the Swift sources name the fields

A search of this tree finds `defaultApprovalTTL` and `defaultReferenceTTL` in one Swift file, `Sources/LaconiqCore/Service/ServiceTypes.swift`:

- the stored properties
- the arguments on `DesktopServiceConfiguration.default`
- the arguments on `DesktopServiceConfiguration.agentPilot`
- the initializer parameters and their defaults
- the two assignments in the initializer

Those lines write the stored properties. The Swift sources contain no read of `defaultApprovalTTL` or `defaultReferenceTTL` after that assignment.

The struct conforms to `Equatable`. This tree has no comparison of two `DesktopServiceConfiguration` values.

`DesktopService` in `Sources/LaconiqCore/Service/DesktopService.swift` keeps the configuration on `configuration`. It reads `allowPhysicalKeyboard` in `init` and in `didSet`, `defaultSessionId` when a call omits a session, and `requireApprovalForMutations` before a mutating action. `dispatchCommand` in `Sources/LaconiqCore/CLI/CLIRunner.swift` reads `configuration.requireApprovalForMutations` on the `type` command when the service is a `DesktopService`. Those reads leave the two TTL properties unread.

## Launches that store the default

`DesktopService.init` defaults `configuration` to `.default`. Every `DesktopService(` call in this tree passes a configuration and omits both TTL arguments, so each stored TTL stays `CorridorIdentity.expiryWindow`.

| Call | File | Arguments the call passes |
| --- | --- | --- |
| `CLIRunner.execute` | `Sources/LaconiqCore/CLI/CLIRunner.swift` | `requireApprovalForMutations: true`, the runner's `allowPhysicalKeyboard`, the runner's `session` as `defaultSessionId` |
| MCP launch | `Sources/laconiq-corridor/main.swift` | `requireApprovalForMutations: true`, the local `allowPhysicalKeyboard` (`true`) |
| `MCPServer.init(driver:)` | `Sources/laconiq-corridor/MCPServer.swift` | `requireApprovalForMutations: true`, `allowPhysicalKeyboard: true` |

A `serviceOverride` on `CLIRunner.execute` skips that construction. `MCPServer.init(service:)` takes a service that already exists.

The Swift identifier `agentPilot` appears on the static property. No Swift file reads `DesktopServiceConfiguration.agentPilot`.

## Lifetimes the service actually applies

`DesktopService.init` builds the stores with their own TTL defaults. The calls are `ReferenceStore()`, `ApprovalStore()`, and `SessionLockManager(baseDirectory:)`. The configuration TTL fields stay on the service.

When `referenceStore` is omitted, the initializer uses `ReferenceStore()`. `ReferenceStore.init` stores `ReferenceStoreConfiguration.default`. `ReferenceStoreConfiguration.defaultTTL` is `CorridorIdentity.expiryWindow`, stored as `max(0.0, defaultTTL)`. `save` sets the session record `expiresAt` to the save time plus `configuration.defaultTTL`. `sweepExpiredSessions` deletes a session file it cannot decode when the file's modification time is older than that same `configuration.defaultTTL`.

When `approvalStore` is omitted, the initializer uses `ApprovalStore()`. `ApprovalStore.init` stores `defaultTTL` as `max(0.0, defaultTTL)`. The parameter default is `CorridorIdentity.expiryWindow`. `createTicket` sets `expiresAt` to `now + defaultTTL`.

When `sessionLockManager` is omitted, the initializer uses `SessionLockManager(baseDirectory: referenceStore.configuration.baseDirectory)`. The manager's `defaultTTL` stays `CorridorIdentity.expiryWindow`. `acquireLock` uses the `ttl` argument when the caller passes one, and `defaultTTL` when `ttl` is omitted.

Pages that quote these fields are [Agent pilot](agent-pilot.md) and [Approval default](approval-default.md).
