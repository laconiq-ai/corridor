# Approval ticket flag

People read **LaconIQ Corridor**.

`--approval-ticket` resumes an approved mutating action from the operator command. The command is `corridor`. The parser is `parseCommand` in `Sources/LaconiqCore/CLI/CLIRunner.swift`. `Sources/laconiq-corridor/main.swift` leaves this flag unread. `execute` removes `--mock`, `--mcp`, the typing flags, `--format`, and `--session` before `parseCommand`. `--approval-ticket` stays in the command tokens.

A copy of the flag placed before the command word is the first token. That token is an unknown command. The runner writes `Unknown command: '<token>'. Run with --help for usage.` with code `INVALID_ARGUMENTS` and returns exit `2`.

## Forms

On `click`, `type`, `set-value`, and `press`, `extractOption` accepts:

- `--approval-ticket <id>`
- `-t <id>`
- `--approval-ticket=<id>`
- `-t=<id>`

A separate flag with no following argument stays in the list, and the ticket stays unset. The `=` forms store the characters after `=`. That text can be empty. An empty string is still present, so dispatch passes it to `executeTicket`.

`-t` means `--approval-ticket` on those four commands. On `find`, `-t` means `--text`.

## Commands that accept the flag

`DesktopServiceConfiguration` in `Sources/LaconiqCore/Service/ServiceTypes.swift` names five mutating operations: click, setValue, type, press, and focus. The operator launch builds `DesktopService` with `requireApprovalForMutations` set to `true`.

Four of those commands read `--approval-ticket`. When the stored id is present, dispatch calls `executeTicket` and, on success, prints a JSON envelope and returns exit `0`.

| Command | Parsed field | Expected action |
| --- | --- | --- |
| `click` | `CLICommand.click` `approvalTicket` | `click` |
| `type` | `CLICommand.type` `approvalTicket` | `type` |
| `set-value` | `CLICommand.setValue` `approvalTicket` | `set-value` |
| `press` | `CLICommand.press` `approvalTicket` | `press` |

### `click`

`click` reads `--ref` / `-r` before it takes a positional ref, then `--headed`, then this flag, then `--session` / `--session-id`. The expected arguments are `refId` and `headed`.

Put the ref before a separate `--approval-ticket <id>` or `-t <id>`. The positional read runs first, and it takes the first word that does not start with `-`. In `corridor click --approval-ticket <id> @s1:e2`, the ref is `<id>` and the ticket is `@s1:e2`. `--ref` claims the ref first. `--approval-ticket=<id>` and `-t=<id>` are one argument each, so the id stays on the ticket.

```sh
corridor click @s1:e2 --approval-ticket <id>
corridor click --ref @s1:e2 --approval-ticket <id>
corridor click --approval-ticket=<id> @s1:e2
```

With the flag absent, `click` calls `service.click`. With approval required, that call stores a ticket and the command exits `5`.

### `type`

`type` reads `--ref` / `-r`, `--text`, `--clear`, this flag, and `--session` / `--session-id` before it takes a positional ref. The flag can sit before the ref. Words that remain, and that do not start with `-`, join with spaces as the text when `--text` is absent. The expected arguments are `refId`, `text`, and `clearExisting`.

```sh
corridor type @s1:e2 hello --approval-ticket <id>
corridor type --approval-ticket <id> @s1:e2 hello
```

With the flag absent, and when the service is a `DesktopService` and the locator exists, the runner stores a `type` ticket and exits `5`. A missing locator throws `elementNotFound` and the command exits `3`.

### `set-value`

`set-value` reads `--ref` / `-r`, `--value` / `-v`, this flag, and `--session` / `--session-id` before the positional ref. The flag can sit before the ref. Words that remain, and that do not start with `-`, join with spaces as the value when `--value` is absent. The expected arguments are `refId` and `value`.

```sh
corridor set-value @s1:e2 hello --approval-ticket <id>
corridor set-value --approval-ticket <id> --ref @s1:e2 hello
```

With the flag absent, `set-value` calls `service.setValue`. With approval required, that call stores a ticket and the command exits `5`.

### `press`

`press` takes the combo as the first bare word, then `--app` / `-a`, `--window` / `-w`, and this flag. `--app` is required. This case passes `sessionId: nil` into `executeTicket`. The expected arguments are `combo`, `app`, and `windowId`. A missing `--window` stores `windowId` as an empty string. A destructive combo is refused in the runner with `DESTRUCTIVE_SHORTCUT_BLOCKED` and exit `1` before `executeTicket` runs.

Put the combo before a separate `--approval-ticket <id>` or `-t <id>`. In `corridor press --approval-ticket <id> cmd+c --app Notes`, the combo is `<id>`. `--approval-ticket=<id>` and `-t=<id>` keep the id on the ticket.

```sh
corridor press cmd+c --app Notes --approval-ticket <id>
corridor press cmd+c --approval-ticket=<id> --app Notes
```

With the flag absent, `press` calls `service.press`. With approval required, that call stores a ticket and the command exits `5`.

## The mutating command that leaves the flag unread

`focus` is the mutating command that leaves `--approval-ticket` unread. `CLICommand.focus` stores a ref and a session. The `focus` case reads one positional ref and `--session` / `-s`.

Dispatch calls `service.focus` on every `focus` command. With approval required, that call stores a new ticket whose action is `focus` and returns `approvalRequired`. The command prints that payload and exits `5`.

The ref is the first word that does not start with `-`. In `corridor focus @s1:e2 --approval-ticket <id>`, the ref is `@s1:e2`. The flag and its value stay in the local list and drop when `parseCommand` returns. In `corridor focus --approval-ticket <id> @s1:e2`, the ref is `<id>`, and `@s1:e2` stays unread. Both calls are `focus`, and both store a new ticket.

```sh
corridor focus @s1:e2
```

Help text says click, type, set-value, press, and focus still require a human approval ticket. The command lines show `[options]` and leave this flag unnamed.

The MCP tool `desktop_focus` reads `approval_ticket` and `approvalTicket` in `Sources/LaconiqCore/Protocol/MCPServerEngine.swift`. When that field is set, the tool calls `executeTicket` with expected action `focus`. That field is a tool argument. `corridor focus` has no flag that supplies it.

## Other commands

`parseCommand` reads `--approval-ticket` on `click`, `type`, `set-value`, and `press`. The other verbs leave the flag in the local argument list. Those verbs are `status`, `doctor`, `permissions`, `list-apps`, `list-windows`, `snapshot`, `approve`, `reject`, `ticket`, `diff`, `find`, `verify`, `takeover`, `release-takeover`, `session-status`, `mcp`, `help`, and `version`.

`approve` and `reject` take a positional ticket id. Their named flag is `--by` / `-b`. `reject` also reads `--reason` / `-r`. They change ticket status. They sit outside the five mutating operations.

A person approves a pending ticket with `corridor approve <ticketId>`. See [Approval](approval.md).
