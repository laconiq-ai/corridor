# Driver

LaconIQ Corridor picks its accessibility driver in `Sources/laconiq-corridor/main.swift` before it starts the MCP server or a command.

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

`CommandLine.arguments.contains("--mock")` is true when one whole argument equals `--mock`. The token can sit anywhere in the list. The mock check is first, so a macOS compile with that argument uses `MockAccessibilityDriver()`.

## Mock driver

A matching `--mock` argument constructs `MockAccessibilityDriver()`.

That type is `Sources/LaconiqMock/MockAccessibilityDriver.swift`. The call uses the empty initializer, which loads the in-memory sample desktop through `populateDefaultApps()`. Each launch gets a new instance.

## Mac driver

With no `--mock` argument, a macOS compile uses `MacOSAccessibilityDriver.shared`.

That type is `Sources/LaconiqMacOS/MacOSAccessibilityDriver.swift`. `shared` is one shared instance. The class is the macOS `PlatformAccessibilityDriver`, built on AXUIElement, AppKit, and CoreGraphics. `main.swift` imports `LaconiqMacOS` inside `#if os(macOS)`.

`Package.swift` limits the package to macOS 13 and links `LaconiqMacOS` into the `laconiq-corridor` executable on macOS. A build of this package on a Mac compiles this branch.

## Other driver

With no `--mock` argument, a compile for any other operating system uses `UnverifiedAccessibilityDriver(platformName: "Unknown")`.

That class is `Sources/LaconiqCore/Driver/CrossPlatformStubs.swift`. The platform name on the instance is `Unknown`. The default detail text is `Unknown accessibility adapter is explicitly UNVERIFIED. Next: run LaconIQ Corridor on a Mac.` `checkPermissions` returns `isGranted: false`, `canPrompt: false`, and a status description that the platform is unverified. `listApplications`, `resolveApplication`, `listWindows`, `captureSnapshot`, `performClick`, `performSetValue`, `performFocus`, `performType`, `performPress`, and `verifyElement` throw `DriverError.unverifiedPlatform` with that platform name and those details.

## After the choice

Both launches receive the driver chosen above.

If the arguments contain `--mcp`, or the first argument after the program path is `mcp`, `main.swift` passes the driver to `DesktopService` and runs `MCPServerEngine` on that service.

Otherwise `main.swift` passes the driver to `CLIRunner`. The runner stores it as `driverOverride` and uses it for any command that creates `DesktopService`.
