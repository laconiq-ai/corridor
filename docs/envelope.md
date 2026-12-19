# CLI JSON envelope

LaconIQ Corridor writes one JSON document to standard output when a CLI command succeeds. `printJSONEnvelope` in `CLIRunner` builds a `CommandEnvelope`, encodes it, and passes the text to the stdout writer. The default writer is `print`, so the process ends that document with a newline.

`corridor mcp` and `corridor --mcp` never take this path. `main.swift` starts `MCPServerEngine` instead, and that engine writes MCP stdout frames.

## Commands

These commands call `printJSONEnvelope` on the success path. The `command` field is the string in that call.

| Command | `command` | `data` |
| --- | --- | --- |
| `version` | `version` | identity object |
| `status` | `status` | `CLIStatusData` |
| `doctor` | `doctor` | `CLIDoctorData` |
| `permissions` | `permissions` | `CLIPermissionsData` |
| `list-apps` | `list-apps` | object with `apps` |
| `list-windows` | `list-windows` | object with `windows` |
| `snapshot` | `snapshot` | `SnapshotResult` |
| `click` | `click` | `ActionExecutionResult` |
| `type` | `type` | `ActionExecutionResult` |
| `set-value` | `set-value` | `ActionExecutionResult` |
| `press` | `press` | `ActionExecutionResult` |
| `focus` | `focus` | `ActionExecutionResult` |
| `approve` | `approve` | `CLIApproveData` |
| `reject` | `reject` | `CLIRejectData` |
| `ticket` | `ticket` | `RedactedTicketResponse` |
| `diff` | `diff` | `SnapshotDiffResult` |
| `find` | `find` | array of `ElementQueryResult` |
| `verify` | `verify` | `StateVerificationResult` |
| `takeover` | `takeover` | `SessionLockRecord` |
| `release-takeover` | `release-takeover` | `SessionLockRecord` |
| `session-status` | `session-status` | `SessionLockRecord` |

`version` writes the envelope before the accessibility driver starts. The other commands write it after the service returns.

`click`, `type`, `set-value`, `press`, and `focus` write the envelope when the action runs, including a replay through `executeTicket`. `press` writes it only after the shortcut passes the destructive-shortcut check.

`status`, `doctor`, and `permissions` write this same envelope when Accessibility is denied. `ok` is true and `accessibility` is `denied`. The process exits `4`. When Accessibility is granted, those three exit `0`. Every other command in the table exits `0` when it writes the envelope.

`help` writes usage text. An empty argument list writes usage text and exits `2`. Parse failures, a missing driver, service failures, a blocked shortcut, and a missing ticket write `printJSONError`. A mutation that stops for approval writes `printApprovalRequired`. Those two objects use `ok` set to false and have no `command` field. They are separate from `CommandEnvelope`.

If encoding throws, `printJSONEnvelope` writes no bytes and the process still returns its exit code. Log lines go to standard error as `[INFO]`, `[WARN]`, and `[ERROR]`. They are outside the document.

## Fields

`CommandEnvelope` has four stored properties.

| Field | JSON | On this path |
| --- | --- | --- |
| `ok` | `ok` | always `true` |
| `command` | `command` | the command string above |
| `data` | `data` | the payload for that command |
| `error` | omitted | left nil |

The encoder is a `JSONEncoder` with `.prettyPrinted` and `.sortedKeys`. Nil optional properties are omitted, so a success document contains `ok`, `command`, and `data`. Keys are alphabetical at every object. The pretty printer uses two spaces and a space on each side of `:`. `/` is escaped as `\/`.

`version` looks like this:

```json
{
  "command" : "version",
  "data" : {
    "app_id" : "com.laconiq.corridor",
    "command" : "corridor",
    "handshake" : "laconiq-corridor 1.3.2",
    "name" : "LaconIQ Corridor",
    "package" : "laconiq-corridor",
    "page" : "https:\/\/corridor.laconiq.ai",
    "version" : "1.3.2"
  },
  "ok" : true
}
```

Those `data` values come from `CorridorIdentity`. `handshake` is the package id, a space, and the version.

### `status`

`accessibility` is `granted` or `denied`. `platform`, `osVersion`, and `architecture` come from the driver status. `isTrusted` is the same Boolean as the grant. These names stay camelCase. This type has no `CodingKeys`.

### `doctor`

`binaryPath` is the resolved executable path from `_NSGetExecutablePath` and `realpath`. `accessibility` and `isTrusted` match `status`.

### `permissions`

`accessibility` is `granted` or `denied`. `isGranted` and `canPrompt` come from the permission status. `guidance` is its description.

### `list-apps` and `list-windows`

`list-apps` sets `data.apps` to an array of `AppInfo`: `pid`, `name`, `bundleId` when present, `isActive`, `isHidden`.

`list-windows` sets `data.windows` to an array of `WindowInfo`: `id`, `title`, `appName`, `pid`, `bounds`, `isFocused`, `isAccessible`. `bounds` is `x`, `y`, `width`, `height`.

### `snapshot`

`snapshot_id`, `app`, `pid`, `element_count`, `tree`, and `diff` when a previous snapshot exists. `tree` is a `UIElementNode`: `ref_id`, `role`, `subrole`, `title`, `value`, `description`, `identifier`, `bounds`, `is_enabled`, `is_focused`, `actions`, `children`. The JSON name `description` is the `desc` property.

### `click`, `type`, `set-value`, `press`, and `focus`

`ActionExecutionResult` keeps its property names: `outcome`, `action`, `targetRefId` when present, `message`, `isRetryable`, `sideEffectState`, `durationMs`, `metadata`. `outcome` is `confirmed`, `acknowledged`, `attempted`, `noEffect`, or `failed`. `metadata` is an object of strings.

### `approve` and `reject`

`approve` writes `ticketId` and `status`. `reject` writes `ticketId`, `status`, and `reason`. `reason` is an empty string when the caller omitted one. `status` is a ticket status raw value: `pending`, `approved`, `consumed`, `rejected`, `expired`, or `invalidated`.

### `ticket`

`ticket_id`, `action`, `ref_id`, `role` when present, `status`, `target_digest`, `arguments_digest`, `created_at`, `expires_at`, `instructions`. Times are Unix seconds. The instructions string tells a person how to approve that ticket. The stored locator and argument text stay off this object.

### `diff`

`base_snapshot_id`, `target_snapshot_id`, `added_elements`, `removed_ref_ids`, `modified_elements`, `summary`. Added elements use the `UIElementNode` names above. Each modified element is `refId`, `role`, and `changes`, because `ElementMutation` has no `CodingKeys`. Each change is `from` and `to` where those values exist. With no prior snapshot, `base_snapshot_id` is empty and `summary` says this is the first snapshot for that app.

### `find`

`data` is a JSON array. Each item has `ref_id`, `role`, `title`, `description`, `value`, `bounds`, `match_score`, and `reason`.

### `verify`

`outcome`, `target_ref_id`, `message`, `verified_state`, `duration_ms`. `outcome` is `confirmed`, `not_completed`, or `outcome_unknown`. `verified_state` is an object of strings.

### `takeover`, `release-takeover`, and `session-status`

`session_id`, `control_state`, and, when present, `locked_by`, `locked_at`, `expires_at`, `takeover_reason`, `takeover_at`, `last_verified_checkpoint`. `control_state` is `available`, `agent_locked`, `human_takeover`, or `suspended`. Times are Unix seconds.

## MCP stdout frame

An MCP stdout frame is the bytes from `writeStdoutFrame`. The engine reads one JSON-RPC message per line from standard input, strips a trailing carriage return, and ignores blank lines. `processMessage` returns response bytes, and `writeStdoutFrame` writes those bytes plus one line feed (`0x0A`). A notification returns no bytes, so it produces no stdout frame. The process stays up and can write another frame for the next request. Diagnostics go to standard error as `[LACONIQ_MCP]` plus a timestamp.

A successful frame is one compact object from `JSONSerialization` with `.sortedKeys`:

| Field | Value |
| --- | --- |
| `jsonrpc` | `2.0` |
| `id` | the request id, or JSON `null` when the request id was null |
| `result` | the method result |

`initialize`, `ping`, and `tools/list` put that result object directly in `result`. `tools/call` puts a tool payload in `result.content`, as one item with `type` `text` and `text` holding a compact JSON string, and sets `result.isError`. For a completed tool that string has its own `ok`, `command`, and `data`. That inner object is text inside the frame. It is a different document from the CLI envelope, and its `command` strings diverge where the tool name diverges:

| CLI `command` | String inside the tool text |
| --- | --- |
| `list-apps` | `list_apps` |
| `list-windows` | `list_windows` |
| `set-value` | `set_value` |
| `reject` | `reject_ticket` |
| `ticket` | `get_ticket` |
| `diff` | `diff_snapshots` |
| `find` | `find_elements` |
| `verify` | `verify_state` |
| `session-status` | `session_status` |
| `takeover` | `human_takeover` |
| `release-takeover` | `human_takeover` |

`status`, `permissions`, `snapshot`, `click`, `type`, `press`, and `focus` use the same command word in both places. `version` and `doctor` are CLI commands. `desktop_approve_ticket` is rejected by the server, so approval stays on `corridor approve`.

A protocol error frame uses `JSONEncoder()` with no `outputFormatting`, then the same line feed. That encoder leaves out a nil `id` and a nil `result`. The object carries `jsonrpc` and `error` (`code`, `message`, and `data` when set). It does not carry `.sortedKeys`.

The CLI document and the MCP frame differ in shape, count, and encoding.

- The CLI document is the `CommandEnvelope`. Its fields are `ok`, `command`, and `data`. The MCP frame is a JSON-RPC 2.0 response. Its fields are `jsonrpc`, `id`, and `result`, or `jsonrpc` and `error`.
- The CLI process writes one pretty-printed document and exits. The MCP process writes one compact frame per response and keeps reading.
- Pretty-printed CLI JSON contains newlines, so splitting standard output on line feeds does not yield one message. An MCP success or error frame is one line, then the delimiter line feed.
- The CLI encoder sorts keys, indents, spaces the colons, and escapes `/`. A success frame is compact, sorted, unspaced, and leaves `/` as itself. An error frame is compact and unsorted.
- A CLI `data` value is JSON. A `tools/call` payload is a JSON string inside `result.content`.
- The CLI document has no request id and no `jsonrpc` member. The MCP frame has no top-level `ok`, `command`, or `data`.

Client launch snippets are in [Clients](clients.md). Tool names and arguments are in [MCP tools](tools.md).
