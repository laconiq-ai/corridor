# Snapshot depth flag

People read **LaconIQ Corridor**.

`corridor snapshot` reads a depth after the command word. The parser is `parseCommand` in `Sources/LaconiqCore/CLI/CLIRunner.swift`. The scan in `execute` leaves `--depth`, `-d`, and `--max-depth` in the argument list. A depth flag placed before the word `snapshot` is the first token. That token is an unknown command. The runner writes `Unknown command: '<token>'. Run with --help for usage.` with code `INVALID_ARGUMENTS` and returns exit `2`.

## Flags

On `snapshot`, the depth read is `--depth` with short `-d`. `--max-depth` is read when that first value is missing or is a text `Int` rejects. `--max-depth` is long-only (`short: nil`).

`extractOption` accepts these forms:

- `--depth <n>`
- `-d <n>`
- `--depth=<n>`
- `-d=<n>`
- `--max-depth <n>`
- `--max-depth=<n>`

The next argument is the value, including an argument that starts with `-`. A bare `--depth`, `-d`, or `--max-depth` with no following argument stays in the list and supplies no value. A form with `=` stores the characters after `=`. That text can be empty.

`Int` parses the text. A value `Int` accepts is stored on the command as `maxDepth`. Any other text consumes that flag and its value, and that read stays empty. When `--depth` stores an integer, `--max-depth` stays in the argument list. When the `--depth` read is empty, `--max-depth` is parsed the same way. When both reads are empty, the command stores no depth.

Help text prints `snapshot --app <Name> [options]`. That page leaves `--depth`, `-d`, and `--max-depth` unlisted.

## Default

The `snapshot` case builds `SnapshotOptions` with `maxDepth: maxDepth ?? 12`. A command that stored no depth uses 12. An integer `Int` accepted, including `0` and a value above the cap, is the stored depth. The default 12 is the missing case.

## Hard cap

`SnapshotOptions.maxDepthCap` in `Sources/LaconiqCore/Driver/DriverTypes.swift` is 50. The comment on that constant says it is the highest depth the accessibility reader walks, and that the schema and the reader share it.

The initializer stores `min(max(maxDepth, 1), SnapshotOptions.maxDepthCap)`. A stored depth below 1 becomes 1. A stored depth above 50 becomes 50. The command passes the parsed integer through that initializer, so this cap is the limit on a CLI snapshot.

`AXElementReader.captureSnapshot` in `Sources/LaconiqMacOS/AXElementReader.swift` clamps again with `min(max(options.maxDepth, 1), SnapshotOptions.maxDepthCap)` and walks with that value. The walk starts at depth 0. A node is included when its depth is less than or equal to the limit. Children are read only when the current depth is still below the limit. At the cap, a node at depth 50 is included and its children are not.

`desktop_snapshot` in `Sources/LaconiqCore/Protocol/ToolRegistry.swift` sets `max_depth` minimum to 1 and maximum to `SnapshotOptions.maxDepthCap`. The schema text says the default is 12 and the cap is that constant. The engine reads `max_depth`, then `maxDepth`, and otherwise uses 12, then builds `SnapshotOptions`, which applies the same clamp.

The mock driver drops a node once `depth` is greater than `options.maxDepth`. Options built with `SnapshotOptions` already hold a depth of at most 50.

```sh
corridor snapshot --app Example --depth 12
```

```sh
corridor snapshot --app Example -d 50
```

```sh
corridor snapshot --app Example --max-depth 12
```
