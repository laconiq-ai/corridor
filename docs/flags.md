# Launch flags

People read **LaconIQ Corridor**.

The executable is `laconiq-corridor`. The typed command is `corridor`. `Sources/laconiq-corridor/main.swift` reads `CommandLine.arguments` before any command runs. It accepts two launch flags, `--mock` and `--mcp`, and it treats the word `mcp` as a launch when that word is argument 1. Argument 0 is the executable path. A match is the whole argument, so `--mock` and `--mcp` match only as those exact tokens.

## `--mock`

An argument equal to `--mock` builds `MockAccessibilityDriver()` and uses it for the whole launch. The flag may sit anywhere in the list.

With no `--mock` argument, a macOS build uses `MacOSAccessibilityDriver.shared`. Any other platform uses `UnverifiedAccessibilityDriver(platformName: "Unknown")`.

That driver is the one passed into `DesktopService` on the MCP launch, and the one passed into `CLIRunner` on an operator launch.

## `--mcp` and `mcp`

`main.swift` starts `MCPServerEngine` when either check is true:

- some argument equals `--mcp`
- argument 1 equals `mcp`

```sh
corridor mcp
corridor --mcp
corridor mcp --mock
corridor --mcp --mock
corridor --mock --mcp
```

Each of those starts the engine. Once either check matches, the remaining arguments are left unread and are not operator commands. `engine.run()` runs, and the process exits `0`.

`corridor --mock mcp` takes the operator path. Argument 1 is `--mock`, and `--mcp` is absent, so `main.swift` calls `CLIRunner.execute` with the mock driver. The runner removes `--mock`, sees `mcp` as its first command word, writes `[INFO] Launching MCP stdio server mode. Typing is on. Handshake: laconiq-corridor 1.3.2` to standard error, and returns `0`. `MCPServerEngine.run()` stays on the branch above.

On the engine path, typing is on for that launch. `main.swift` sets `allowPhysicalKeyboard` to `true`. Approval stays required: `requireApprovalForMutations` is `true`. Destructive shortcuts stay blocked inside the service.

The launch starts with no account and no broker file. `LACONIQ_MCP_BROKER_CONTEXT` is optional. A missing or empty value leaves the broker unset. Any other value is loaded with `BrokerContext.loadFromEnvironment()`. A value that does not load writes `[LACONIQ_BROKER_FATAL]` and the reason to standard error, then exits `1`. A loaded file installs `BrokerAllowlistGate` from that file's effective policy.

`AuditEmitter()` has to start. On failure, standard error receives `[LACONIQ_FATAL] Audit logging could not start:` followed by the reason and `Next: confirm this user can write the temporary directory, then start again.` The process exits `1`.

`DesktopService` has to start. On failure, standard error receives `[LACONIQ_FATAL] Desktop service could not start:` followed by the reason and `Next: read the reason, fix it, then start again.` The process exits `1`.

The tool list for this launch is in [MCP tools](tools.md).

## Operator launch

A launch that matches neither MCP check is operator-only. `main.swift` constructs `CLIRunner` with the driver chosen above, passes the original argument list, including `--mock` when it is present, and exits with the code `execute` returns.
