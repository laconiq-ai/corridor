# Build

LaconIQ Corridor is the Mac product in this package.

`Package.swift` sets the platform to macOS 13 and names one executable, `laconiq-corridor`. The manifest has no separate Apple Silicon target and no separate Intel target. `swift build` writes one executable for the Mac you run it on, Apple Silicon or Intel.

```sh
swift build
```

The executable is `.build/debug/laconiq-corridor`.

`swift test` needs XCTest. This machine does not have XCTest. The active developer directory is `/Library/Developer/CommandLineTools`, and `xctest` is not installed. `Package.swift` names no test target. On this machine `swift test` reports `error: no tests found; create a target in the 'Tests' directory`.
