# Short flags

People read **LaconIQ Corridor**.

The command is `corridor`. The parser is `CLIRunner` in `Sources/LaconiqCore/CLI/CLIRunner.swift`. `execute` scans the arguments after the executable path. `parseCommand` reads the words that scan leaves. `Sources/laconiq-corridor/main.swift` reads `--mock` and `--mcp` before `CLIRunner`. That file has no short flag.

A short flag is one whole argument: a single `-` and one letter. An option that takes a value also accepts that letter with `=` and the value. The argument `-as` stays one argument.

## Every short flag

| Short flag | Long flag | Where the parser accepts it |
| --- | --- | --- |
| `-a` | `--app` | `snapshot`, `press`, `diff`, `find` |
| `-b` | `--by` | `approve`, `reject`, `takeover` |
| `-c` | `--checkpoint` | `release-takeover` |
| `-d` | `--depth` | `snapshot` |
| `-f` | `--format` | the scan in `execute` |
| `-h` | `--help` | the command word in `parseCommand` |
| `-i` | `--id` | `find` |
| `-k` | `--enable-keyboard` | the scan in `execute` |
| `-k` | `--allow-physical-keyboard` | the scan in `execute` |
| `-l` | `--limit` | `find` |
| `-r` | `--ref` | `click`, `type`, `set-value`, `verify` |
| `-r` | `--reason` | `reject`, `takeover` |
| `-r` | `--role` | `find` |
| `-s` | `--session` | the scan in `execute`, and `parseCommand` on the commands listed under `-s` below |
| `-s` | `--skeleton` | `snapshot` in `parseCommand` |
| `-t` | `--approval-ticket` | `click`, `type`, `set-value`, `press` |
| `-t` | `--text` | `find` |
| `-v` | `--version` | the command word in `parseCommand` |
| `-v` | `--value` | `set-value`, `find` |
| `-w` | `--window` | `snapshot`, `press` |

`parseCommand` lists `-s` for `--session` on `snapshot`, `click`, `type`, `set-value`, `focus`, `diff`, `find`, `verify`, `takeover`, `release-takeover`, and `session-status`.

## Scan in `execute`

The scan removes each match before `parseCommand`.

`-k` is the exact token `-k`. It sets the same typing switch as `--enable-keyboard` and `--allow-physical-keyboard`.

`-f` matches `--format` as `-f <value>`, as `-f=<value>`, and as a final `-f` with no value. The scan drops the flag and any value. Later code never reads a format from this flag.

`-s` matches `--session` as `-s <id>` and as `-s=<id>`. The flag may sit before or after the command word. Each match replaces the stored id, and the last match remains. The stored id starts as `default`. `-s=` stores the text after `=`. That text can be empty. `-s` with no following argument writes `Missing value for option '--session'` to standard error, prints JSON with code `INVALID_ARGUMENTS`, and returns exit `2`.

## Command word

The first word left after the scan is the command. `-h` matches `--help`. `-v` matches `--version`. Those cases also match the words `help` and `version`.

On `set-value` and `find`, a later `-v` matches `--value`.

## Options in `parseCommand`

`extractFlag` matches the short token exactly and takes no value. `snapshot` uses that for `-s` and `--skeleton`.

`extractOption` matches the short token and takes the next argument as the value. It also matches a token that begins with the short flag plus `=`. A short option with no following argument stays in the argument list and supplies no value. The next argument is taken when it is present, including an argument that starts with `-`.

On `snapshot`, the `--skeleton` check runs before the `--session` check. An exact `-s` that reaches `parseCommand` matches `--skeleton`. A token `-s=<id>` stays past the skeleton check and matches `--session` there.

The scan in `execute` runs first. It takes every `-s <id>` and every `-s=<id>` as `--session`, and a bare `-s` stops in that scan. `parseCommand` then uses the scanned id as `defaultSession` on each command that also lists `-s` for `--session`. `snapshot`, `click`, `type`, and `set-value` also read `--session-id`. The scan leaves `--session-id` in place, so a present `--session-id` is the id stored on that command.

`find` reads `-l` with `Int`. A value `Int` accepts becomes the limit. Any other value leaves the limit unset.

`snapshot` reads `-d` with `Int`, then `--max-depth` when `-d` supplied no integer.

## Commands with no short flag

`status`, `doctor`, `permissions`, `list-apps`, `list-windows`, `ticket`, and `mcp` pass no short flag to `extractFlag` or `extractOption`.

## Long flags with no short flag

The parser accepts these with `short: nil`, or as a long token only.

- `--prompt` on `permissions`
- `--max-depth` and `--interactive-only` on `snapshot`
- `--headed` on `click`
- `--text` and `--clear` on `type`
- `--session-id` on `snapshot`, `click`, `type`, and `set-value`
- `--expected-role`, `--expected-value`, and `--expected-desc` on `verify`
- `--mock` and `--mcp` in the scan in `execute`
