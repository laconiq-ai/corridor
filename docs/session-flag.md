# Session flag

People read **LaconIQ Corridor**.

`--session` sets the session id for an operator command. The command is `corridor`.

## Where it is parsed

`CLIRunner.execute` in `Sources/LaconiqCore/CLI/CLIRunner.swift` scans every argument after the executable path. `Sources/laconiq-corridor/main.swift` leaves this flag unread. `corridor mcp` and `corridor --mcp` start in `main.swift`, so that launch builds `DesktopService` from the configuration default.

The scan accepts four forms:

- `--session <id>`
- `-s <id>`
- `--session=<id>`
- `-s=<id>`

The flag may sit before or after the command word. Each match replaces the stored id, so the last match in the list is the one that remains. The scan removes those tokens before `parseCommand` runs.

`--session` or `-s` with no following argument writes `Missing value for option '--session'` to standard error, prints JSON with code `INVALID_ARGUMENTS`, and returns exit `2`. `--session=` and `-s=` store the characters after `=`. That text can be empty.

`parseCommand` receives the scanned id as `defaultSession`. `snapshot`, `click`, `type`, `set-value`, `focus`, `diff`, `find`, `verify`, `takeover`, `release-takeover`, and `session-status` look again for `--session` and `-s`. The scan has already removed those tokens, so that second look uses `defaultSession`.

`snapshot`, `click`, `type`, and `set-value` also accept `--session-id`. The first scan leaves `--session-id` in place. When it is present, that value is the id stored on the command. The scanned `--session` value stays on `DesktopServiceConfiguration.defaultSessionId` for the process.

`snapshot` also lists `-s` as the short form of `--skeleton` inside `parseCommand`. The scan in `execute` runs first and treats `-s` as this session flag.

Help text lists `--session <id>, -s <id>` as `Session namespace (default: "default")`.

## Default when it is omitted

The scan starts the id at the string `default`. Omitting all four forms leaves that string in place.

On an operator launch, `execute` passes that string as `defaultSessionId` when it builds `DesktopService`. `DesktopServiceConfiguration` uses the same string `default` when a caller leaves `defaultSessionId` unset. The MCP launch in `main.swift` does that, so the MCP process stays on `default`.

## Commands that use the id

These commands store the id and pass it into the service call:

- `snapshot` passes it to `snapshot`.
- `click` passes it to `click`. With `--approval-ticket`, it passes the id to `executeTicket`.
- `type` uses it to load the locator, to create the approval ticket, and to call `type`. With `--approval-ticket`, it passes the id to `executeTicket`.
- `set-value` passes it to `setValue`. With `--approval-ticket`, it passes the id to `executeTicket`.
- `focus` passes it to `focus`.
- `diff` passes it to `snapshot`.
- `find` passes it to `snapshot`, then filters that snapshot.
- `verify` passes it to `verifyState`.
- `takeover` passes it to `initiateTakeover`.
- `release-takeover` passes it to `releaseTakeover`.
- `session-status` passes it to `getSessionControlStatus`.

`press` has no session field. The first call passes `sessionId: nil` into `DesktopService.press`. That method reads `configuration.defaultSessionId`, the scanned id, for the takeover check and for the approval ticket. A replay with `--approval-ticket` passes `sessionId: nil` into `executeTicket`. `executeTicket` compares a session only when `sessionId` has a value, and its takeover check reads the session stored on the ticket.

These commands leave the id unread: `status`, `doctor`, `permissions`, `list-apps`, `list-windows`, `approve`, `reject`, `ticket`, `help`, `version`, and `mcp`.

When `CLIRunner` itself sees `mcp` or `--mcp`, the scan has already stored the id. The runner then returns exit `0` without building a service. The MCP server that reads standard input is the launch in `main.swift`.
