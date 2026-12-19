# Approval default

People read **LaconIQ Corridor**.

`requireApprovalForMutations` is a stored `Bool` on `DesktopServiceConfiguration` in `Sources/LaconiqCore/Service/ServiceTypes.swift`. The comment on the property says: if true, mutating operations (click, setValue, type, press, focus) require out-of-turn approval tickets rather than executing directly.

## Configuration default

The initializer argument defaults to `false`.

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

A call that omits the argument stores `false`. `self.requireApprovalForMutations = requireApprovalForMutations` is the write of the stored property. `CorridorIdentity.expiryWindow` is 900 seconds.

`DesktopServiceConfiguration.default` calls that initializer with `requireApprovalForMutations: false`. The other arguments on the preset are `allowPhysicalKeyboard: false`, `defaultSessionId: "default"`, and both TTLs set to `CorridorIdentity.expiryWindow`.

`DesktopService.init` in `Sources/LaconiqCore/Service/DesktopService.swift` defaults its `configuration` argument to `.default` and assigns that value to `self.configuration`. A service built with that default holds `false`. `configuration` is a `var`, and its `didSet` copies `allowPhysicalKeyboard` onto the driver. That initializer assignment is the only write of `configuration` in this tree.

## Call sites that set the argument

Five calls pass `requireApprovalForMutations` by name.

| Call | File | Value |
| --- | --- | --- |
| `DesktopServiceConfiguration.default` | `Sources/LaconiqCore/Service/ServiceTypes.swift` | `false` |
| `DesktopServiceConfiguration.agentPilot` | `Sources/LaconiqCore/Service/ServiceTypes.swift` | `true` |
| `CLIRunner.execute` | `Sources/LaconiqCore/CLI/CLIRunner.swift` | `true` |
| MCP branch of `main.swift` | `Sources/laconiq-corridor/main.swift` | `true` |
| `MCPServer.init(driver:)` | `Sources/laconiq-corridor/MCPServer.swift` | `true` |

### `default`

The preset passes `false`, the same value as the initializer default.

Every `DesktopService(` call in this tree passes its own configuration. The launches below are those calls. `.default` remains the default argument of `DesktopService.init`.

### `agentPilot`

`agentPilot` passes `requireApprovalForMutations: true` and `allowPhysicalKeyboard: false`. The session id and both TTLs match `default`. The name `agentPilot` appears only on that preset.

### Operator commands

On a launch that is not the MCP branch, `Sources/laconiq-corridor/main.swift` builds `CLIRunner(driver: driver)` and calls `execute`. `serviceOverride` stays nil. `driverOverride` is the launch driver.

`execute` builds this configuration when `serviceOverride` is nil and a driver is in hand:

```swift
DesktopServiceConfiguration(
    requireApprovalForMutations: true,
    allowPhysicalKeyboard: allowPhysicalKeyboard,
    defaultSessionId: session
)
```

The approval argument is the literal `true`. `allowPhysicalKeyboard` starts true when `LACONIQ_ALLOW_KEYBOARD` equals `1`. `--enable-keyboard`, `--allow-physical-keyboard`, and `-k` set it true. `session` starts as `default` and follows `--session` or `-s`. `defaultApprovalTTL` and `defaultReferenceTTL` stay on the initializer defaults.

`execute` returns before that construction in these cases:

- Nothing follows the program path. Help is printed. Exit `2`.
- A separate `--session` or `-s` has no following argument. Exit `2`.
- The arguments contain `--mcp`, or the first command word is `mcp`. Standard error receives `[INFO] Launching MCP stdio server mode. Typing is on. Handshake: laconiq-corridor 1.3.2`. Exit `0`.
- Global flags leave no command word. Help is printed. Exit `2`.
- Parsing throws. Exit `2`.
- The command is `help`. Exit `0`.
- The command is `version`. A JSON envelope is printed. Exit `0`.
- `serviceOverride` is nil, `driverOverride` is nil, and `--mock` is absent. `resolveNativeDriver()` returns nil. Exit `1`.

The binary passes the driver, so an operator command that gets past those returns uses this service. The flag on it is `true` for commands that mutate and for commands that do not. A thrown `DesktopService` initializer returns exit `1` from that same `do`.

A non-nil `serviceOverride` is the service `execute` uses for the command. That branch leaves `DesktopServiceConfiguration` unbuilt.

### MCP start in `main.swift`

`isMcp` is true when any argument equals `--mcp`, or when the first argument is `mcp`. That branch sets a local `allowPhysicalKeyboard` to `true` and builds:

```swift
DesktopServiceConfiguration(
    requireApprovalForMutations: true,
    allowPhysicalKeyboard: allowPhysicalKeyboard
)
```

The comment above the local says typing is on for this launch and approval stays required. `defaultSessionId`, `defaultApprovalTTL`, and `defaultReferenceTTL` stay on the initializer defaults. The service is passed to `MCPServerEngine`, and `run()` is called.

`corridor --mock mcp` and `corridor --session work mcp` have a flag as argument 1 and contain no `--mcp`, so `isMcp` is false. `main.swift` calls `CLIRunner.execute`. The runner returns on the `mcp` verb before it builds a configuration.

### `MCPServer.init(driver:)`

`Sources/laconiq-corridor/MCPServer.swift` builds:

```swift
DesktopServiceConfiguration(
    requireApprovalForMutations: true,
    allowPhysicalKeyboard: true
)
```

The session id and both TTLs stay on the initializer defaults. `init(service:)` stores the caller's service and builds no configuration. The type `MCPServer` appears only in that file. `corridor mcp` and `corridor --mcp` set the flag in `main.swift`.

## Reads

The stored Bool is read at six sites. Each site uses the value stored by the construction above.

`DesktopService.click`, `setValue`, and `focus` check it after the takeover check and after the ref loads. A stored `true` creates a ticket through `createApprovalTicket` and returns `.approvalRequired`. A stored `false` continues to the live check and the matching driver call.

`DesktopService.type` and `DesktopService.press` check `allowPhysicalKeyboard` before this flag. A false typing flag throws `pilotKeyboardDisabled` and skips the approval check. With typing on, a stored `true` creates a ticket and returns `.approvalRequired`. A stored `false` continues to the driver call. `press` parses the combo, refuses a destructive combo, and requires an app before either check. The driver methods on each side of the ticket are in [Driver calls](driver-calls.md).

The operator `type` command reads the flag in `CLIRunner.execute` when `--approval-ticket` is absent and the service is a `DesktopService`. A missing ref throws `elementNotFound`. When the ref exists and the stored flag is `true`, the runner calls `approvalStore.createTicket` for action `type`, prints the approval pause, and returns exit `5` before `service.type`. `service.type` runs when the service is not a `DesktopService`, and when it is a `DesktopService` whose stored flag is `false`.

The ticket a person approves is described in [Approval](approval.md).
