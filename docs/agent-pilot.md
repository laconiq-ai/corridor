# Agent pilot

People read **LaconIQ Corridor**.

`DesktopServiceConfiguration.agentPilot` is a public static property in `Sources/LaconiqCore/Service/ServiceTypes.swift`. The property calls the `DesktopServiceConfiguration` initializer and stores the result.

## Fields

The initializer writes five stored properties. `agentPilot` passes all five by name.

```swift
public static let agentPilot = DesktopServiceConfiguration(
    requireApprovalForMutations: true,
    allowPhysicalKeyboard: false,
    defaultSessionId: "default",
    defaultApprovalTTL: CorridorIdentity.expiryWindow,
    defaultReferenceTTL: CorridorIdentity.expiryWindow
)
```

`CorridorIdentity.expiryWindow` in `Sources/LaconiqCore/CorridorIdentity.swift` is `900`. The comment on that constant says one lifetime for approval tickets and element locators: 15 minutes.

| Property | Value `agentPilot` passes | Initializer default | `DesktopServiceConfiguration.default` |
| --- | --- | --- | --- |
| `requireApprovalForMutations` | `true` | `false` | `false` |
| `allowPhysicalKeyboard` | `false` | `false` | `false` |
| `defaultSessionId` | `"default"` | `"default"` | `"default"` |
| `defaultApprovalTTL` | `CorridorIdentity.expiryWindow` | `CorridorIdentity.expiryWindow` | `CorridorIdentity.expiryWindow` |
| `defaultReferenceTTL` | `CorridorIdentity.expiryWindow` | `CorridorIdentity.expiryWindow` | `CorridorIdentity.expiryWindow` |

`requireApprovalForMutations` is the one argument that differs from `DesktopServiceConfiguration.default` and from the initializer defaults.

The comment on `requireApprovalForMutations` says: if true, mutating operations (click, setValue, type, press, focus) require out-of-turn approval tickets rather than executing directly. The preset passes `true`.

The comment on `allowPhysicalKeyboard` says: Pilot guardrail: strictly disables physical keyboard injection when false. The preset passes `false`.

The comment on `defaultSessionId` says: Default persistent session identifier for reference storage. The preset passes the string `default`.

The comment on `defaultApprovalTTL` says: Default TTL for approval tickets in seconds (default: 15 minutes / 900s). The preset passes `CorridorIdentity.expiryWindow`.

The comment on `defaultReferenceTTL` says: Default TTL for reference store locators in seconds. Same 15-minute window as tickets. The preset passes `CorridorIdentity.expiryWindow`.

No Swift file reads `configuration.defaultApprovalTTL` or `configuration.defaultReferenceTTL`. `ApprovalStore.init` stores its own `defaultTTL`, defaulting to `CorridorIdentity.expiryWindow`. `ApprovalStore.createTicket` sets `expiresAt` to `now + defaultTTL`. `ReferenceStoreConfiguration.defaultTTL` also defaults to `CorridorIdentity.expiryWindow`. Those stores do not read the two configuration properties.

## Callers

A search of this tree finds the Swift identifier `agentPilot` only on that static property. No Swift file reads `DesktopServiceConfiguration.agentPilot` or `.agentPilot`.

`DesktopService.init` in `Sources/LaconiqCore/Service/DesktopService.swift` defaults its `configuration` argument to `.default`.

Three `DesktopService(` calls build a fresh `DesktopServiceConfiguration`. The identifier `agentPilot` is absent from those files.

| Call | File | `requireApprovalForMutations` | `allowPhysicalKeyboard` | `defaultSessionId` | Both TTLs |
| --- | --- | --- | --- | --- | --- |
| MCP branch | `Sources/laconiq-corridor/main.swift` | `true` | local `true` | omitted | omitted |
| `MCPServer.init(driver:)` | `Sources/laconiq-corridor/MCPServer.swift` | `true` | `true` | omitted | omitted |
| `CLIRunner.execute` | `Sources/LaconiqCore/CLI/CLIRunner.swift` | `true` | the runner variable | the runner `session` | omitted |

An omitted argument keeps the initializer default: session id `"default"`, and both TTLs `CorridorIdentity.expiryWindow`.

The MCP branch in `main.swift` assigns its local `allowPhysicalKeyboard` to `true` before the call. The comment above that assignment says typing is on for this launch and approval stays required.

`CLIRunner.execute` starts `allowPhysicalKeyboard` true when `LACONIQ_ALLOW_KEYBOARD` equals `1`. `--enable-keyboard`, `--allow-physical-keyboard`, and `-k` set it true. `session` starts as `default` and follows `--session` or `-s`. A non-nil `serviceOverride` skips this construction.

Pages under `docs/` that name `agentPilot` are descriptions, and they are not call sites: [Typing flag](typing-flag.md), [Driver calls](driver-calls.md), and [Approval default](approval-default.md).
