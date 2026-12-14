# Driver override

People read **LaconIQ Corridor**.

A command process holds one accessibility driver. `CLIRunner` stores that object on `driverOverride`. `DesktopService` stores the same object on `driver`.

## One reference

`PlatformAccessibilityDriver` in `Sources/LaconiqCore/Driver/PlatformAccessibilityDriver.swift` is a class protocol (`AnyObject`). Storing it copies the reference.

`CLIRunner` in `Sources/LaconiqCore/CLI/CLIRunner.swift` keeps the initializer argument on `driverOverride`:

```swift
public var driverOverride: PlatformAccessibilityDriver?

self.driverOverride = driver
```

`DesktopService` in `Sources/LaconiqCore/Service/DesktopService.swift` keeps the object it is given:

```swift
public let driver: PlatformAccessibilityDriver

self.driver = driver
self.driver.allowPhysicalKeyboard = configuration.allowPhysicalKeyboard
```

A later change to `configuration` writes `allowPhysicalKeyboard` again through `didSet`. That write lands on the object `driverOverride` still holds.

## The instance from `main.swift`

`Sources/laconiq-corridor/main.swift` chooses the instance once, before the MCP server branch and the command branch.

```swift
let isMock = CommandLine.arguments.contains("--mock")
let driver: PlatformAccessibilityDriver

if isMock {
    driver = MockAccessibilityDriver()
} else {
    #if os(macOS)
    driver = MacOSAccessibilityDriver.shared
    #else
    driver = UnverifiedAccessibilityDriver(platformName: "Unknown")
    #endif
}
```

A whole argument equal to `--mock` builds a new `MockAccessibilityDriver()`. A macOS launch without that argument uses `MacOSAccessibilityDriver.shared`. Any other operating system uses `UnverifiedAccessibilityDriver(platformName: "Unknown")`.

Arguments that contain `--mcp`, or whose first argument after the program path is `mcp`, pass this `driver` into a `DesktopService` built in `main.swift` and run `MCPServerEngine`. That launch ends before `CLIRunner`.

Every other launch passes the same local into the runner:

```swift
let runner = CLIRunner(driver: driver)
let exitCode = runner.execute(arguments: args)
```

`init` sets `driverOverride` to that object. `resolveNativeDriver()` returns nil, and its comment says the native driver is injected by `main.swift` or tests. `CLIRunner(driver:)` is that injection for the executable.

## What `execute` shares

`execute` returns before it builds a service when the argument list is empty, parsing fails, the command is `help` or `version`, or a token is `mcp`. `driverOverride` stays as `init` set it.

When a command reaches driver resolution and `serviceOverride` is set, `execute` uses that service. `driverOverride` stays unread.

When `serviceOverride` is nil, `execute` reads `driverOverride` first:

```swift
if let customDriver = driverOverride {
    driver = customDriver
} else if isMock {
    driver = resolveMockDriver()
} else {
    guard let native = resolveNativeDriver() else {
        logError("No accessibility driver available on this platform.")
        printJSONError(code: "INTERNAL_ERROR", message: "No accessibility driver available.", exitCode: .internalError)
        return CLIExitCode.internalError.rawValue
    }
    driver = native
}
```

The executable sets `driverOverride`, so `customDriver` is the instance from `main.swift`. `execute` builds the service with that reference:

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

`allowPhysicalKeyboard` is true when `LACONIQ_ALLOW_KEYBOARD` is `1`, or when the arguments include `--enable-keyboard`, `--allow-physical-keyboard`, or `-k`. `DesktopService.init` copies that flag onto `driver.allowPhysicalKeyboard`. `driver` and `driverOverride` are one object, so the flag sits on the runner's instance.

`dispatchCommand` calls the service, and the service calls methods on `driver`. Those calls use the object stored in `driverOverride`.

A `--mock` argument logs `Running with MockAccessibilityDriver (--mock engaged).` after the driver is chosen. On the executable path the chosen object is still `driverOverride`: the `MockAccessibilityDriver()` from `main.swift`.

With both overrides nil, a `--mock` argument uses `resolveMockDriver()`, which returns `UnverifiedAccessibilityDriver(platformName: "mock")`. With both overrides nil and no `--mock` argument, `resolveNativeDriver()` returns nil. `execute` then returns exit code `1` and JSON code `INTERNAL_ERROR` with the message `No accessibility driver available.`
