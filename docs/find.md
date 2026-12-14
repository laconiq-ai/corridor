# Find

LaconIQ Corridor looks up elements with `corridor find` and the MCP tool `desktop_find_elements`. Both capture one snapshot, then `DesktopService.queryElements` walks that tree. The response is the match list.

## Where it runs

`corridor find` is parsed in `Sources/LaconiqCore/CLI/CLIRunner.swift`. `desktop_find_elements` is registered in `Sources/LaconiqCore/Protocol/ToolRegistry.swift` and dispatched in `Sources/LaconiqCore/Protocol/MCPServerEngine.swift`. The walk is `queryElements` in `Sources/LaconiqCore/Service/DesktopService.swift`.

The tool schema sets `readOnlyHint` and `destructiveHint` false. Find performs no click, type, set-value, press, or focus, and it creates no approval ticket. The capture reads the accessibility tree and writes locators into the session file.

## The snapshot it searches

Both calls use `snapshot(app:options:sessionId:)` with `SnapshotOptions.default`:

- `skeleton` is false, so empty groups stay in the tree.
- `maxDepth` is 12.
- `maxElementCount` is 1000.
- `maxStringLength` is 256.
- `includeBounds` is true.
- `targetWindowId` is nil. On macOS the walk starts at the application element. The mock driver walks the first window of that app.

Find leaves those six values at the defaults above. The walk sees the tree that capture returns.

On macOS, `AXElementReader` stops at depth 12 and at 1000 elements. It shortens title, description, identifier, and value to 256 characters before the walk sees them. A secure field is stored as the value `[PROTECTED_SECURE_FIELD]`, and a value filter compares that placeholder. The reader sets a 2 second accessibility messaging timeout on the application element, and sets `AXEnhancedUserInterface` and `AXManualAccessibility` on that element.

`--mock` uses `MockAccessibilityDriver`. That capture honors `maxDepth`, writes the same secure-field placeholder, and keeps the mock node's own strings and child list.

Each element receives a `ref_id` of the form `@<snapshotId>:e<n>`. On macOS the snapshot id is `s<pid>_<low 16 bits of the unix time>_<counter>`. The mock driver uses `s<index>`.

`snapshot` stores those locators in the session file under the temporary directory, in `laconiq-corridor-<uid>`. The session file is mode `0600`. The session record and each locator last 15 minutes (`expiryWindow` is 900 seconds). The store keeps 500 locators for the session. A save past that drops the oldest by `createdAt`. A macOS capture can record up to 1000 locators, and save then keeps the 500 newest. `queryElements` still walks the captured tree, so a match can name a `ref_id` that this save already dropped. A later click, type, set-value, focus, or verify resolves a ref that is still stored and unexpired.

The same snapshot replaces the in-process last snapshot for that app. A later `diff` in that process compares against it. The find output itself is the match list. A new `corridor` process starts with an empty cache.

## Which app and session

The app is required.

```sh
corridor find --app <app> [--role <role>] [--text <text>] [--value <value>] [--id <identifier>] [--limit <n>]
```

`--app` / `-a`, or one positional app, names the target. `AppQuery.fromString` reads an integer as a PID, a token that contains `.` and no space as a bundle id, and any other string as a name.

The session is the launch session: `--session <id>`, `-s <id>`, `--session=<id>`, or `-s=<id>`. The default is `default`. The launch scan takes that flag before the verb. The MCP arguments are `session_id` and `sessionId`, in that order. When both are absent, the service uses `default`. A session id is 1 to 64 characters from letters, digits, `-`, and `_`.

## Filters

Every filter that is set has to match. The walk is depth-first. A node that fails a filter is skipped, and the walk continues into its children. A node that matches is recorded, and its children are still walked. `ElementQueryCriteria` also has `isFocused` and `isEnabled`. These two callers leave both unset, so focus and enabled state stay out of the filter.

Comparison is case-insensitive (`localizedCaseInsensitiveContains`). A missing or empty field fails a filter that asks for that field.

The command and the tool fill the criteria like this:

| Filter | Command | MCP argument | Rule | Added to the score |
| --- | --- | --- | --- | --- |
| Role | `--role`, `-r` | `role` | Substring of `role` or `subrole` | 0.2 |
| Text | `--text`, `-t` | `text` | Written to both `titleContains` and `descContains`. Title and description must each be non-empty and contain the text | Title equal to the query: 0.4. Title contains the query: 0.25. Description contains the query: 0.2 |
| Value | `--value`, `-v` | `value` | Non-empty value contains the text | 0.2 |
| Identifier | `--id`, `-i` | `identifier` | Non-empty identifier contains the text | Equal to the query: 0.4. Contains the query: 0.25 |

Text is one string applied to both fields. A button titled Save with an empty description fails `--text Save`. The tool description states the same rule: when text is set, both the title and the description must contain it. Equality for the higher title and identifier scores is the whole field compared with `lowercased()`.

An empty string still counts as set. A non-empty field contains the empty string, so `--text ""` keeps nodes whose title and description are both non-empty.

With no filters set, every node in the captured tree matches.

## Score, order, and limit

The raw score starts at 0 and adds the amounts above for each filter that passes. `match_score` is that sum, raised to 0.1 when the sum is lower, and cut at 1.0. Unfiltered matches score 0.1. `reason` is `All matched` when no filter was set. Otherwise it is `Matched: ` plus the hits, joined by `, `. A role hit is `role '<element role>'`. The other hits are the words `title`, `desc`, `value`, and `identifier`.

The list is sorted by `match_score`, highest first. Equal scores have no further key. The cap is `maxResults`, or 25 when `maxResults` is nil. The cut keeps that many rows from the front of the sorted list. A limit of 0 returns an empty list. The cut is `Array.prefix`, so the count is 0 or greater.

On the command, `--limit` / `-l` is parsed with `Int`. A missing limit, or a value `Int` cannot read, leaves the cap at 25. On the tool, a JSON number is read as `NSNumber` and taken with `intValue`. A missing or non-numeric `limit` is 25.

## What a match contains

Each item is an `ElementQueryResult`. The JSON names are its coding keys:

- `ref_id`
- `role`
- `title`
- `description`
- `value`
- `bounds`, an object with `x`, `y`, `width`, and `height`, or null when the element has no frame
- `match_score`
- `reason`

The role filter also reads `subrole` on the node, and the identifier filter reads `identifier` on the node. The JSON object stops at the keys above.

The command prints a `CommandEnvelope` on standard output. `ok` is true, `command` is `find`, and `data` is the array. The encoder pretty-prints and sorts keys. The process exits `0`.

The tool returns `ok` true, `command` `find_elements`, and `data` as that array. That object is the text content of the tool result, with `isError` false. The published name is `desktop_find_elements`. A call named `find_elements` is canonicalized to that name. The schema requires `app`, sets `additionalProperties` to false, and describes `limit` as default 25.

```json
{"app": "Example", "role": "AXButton", "text": "Save", "limit": 25}
```

`role` may be a full accessibility role, such as `AXButton` or `AXTextArea`, or a substring such as `button`.

## When the lookup fails

A command with no app exits `2`. The code is `INVALID_ARGUMENTS`. The message is `Missing required argument: --app <Name|PID|bundleId>`. Standard error receives `[ERROR]` plus that message. The JSON error goes to standard output.

A tool call with no `app` raises `MISSING_ARGUMENT`. The message says `Parameter 'app' is required`.

An app that is not running exits `3`. The service code is `APP_NOT_FOUND`. The command writes `code` as `NOT_FOUND` and `error_code` as `APP_NOT_FOUND`. The message names the query and points at `corridor list-apps`. A name that matches more than one running app is `AMBIGUOUS_APP_NAME` and exits `2`. The message lists `name (PID: n)` for each candidate.

Accessibility permission denied exits `4` with `PERMISSION_DENIED`. A session id outside the allowed shape exits `2` with `INVALID_SESSION_ID`.

Those failures return an error object. An empty `data` array with `ok` true means the snapshot completed and no node matched.
