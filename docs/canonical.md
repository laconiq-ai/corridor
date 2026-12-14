# Canonical names

People read **LaconIQ Corridor**.

A `tools/call` request names the tool in `params.name`. `MCPServerEngine.handleToolsCall` in [`Sources/LaconiqCore/Protocol/MCPServerEngine.swift`](../Sources/LaconiqCore/Protocol/MCPServerEngine.swift) reads that field as a string, runs `canonicalizeToolName`, and passes the result to `dispatchToolExecution`. The switch selects a case only when the result equals the case label character for character.

A missing `name`, or a `name` that is not a string, returns invalid params. That request never reaches `canonicalizeToolName`.

## Rewrite

```swift
private func canonicalizeToolName(_ name: String) -> String {
    if name.hasPrefix("desktop_") { return name }
    return "desktop_\(name.replacingOccurrences(of: "-", with: "_"))"
}
```

`hasPrefix("desktop_")` and the hyphen replacement are case-sensitive. The hyphen is the character `-`. Every other character stays, including spaces, `/`, and `_`.

A name that begins with `desktop_` is returned as written. A hyphen after that prefix stays a hyphen.

A name that does not begin with `desktop_` has each `-` replaced with `_`, and then `desktop_` is added at the front.

## Spellings that match

Two call names match when `canonicalizeToolName` returns one string. That string runs a tool when it equals a `dispatchToolExecution` case.

An unprefixed name matches `desktop_<body>` when replacing each `-` with `_` produces `<body>`. The prefixed spelling matches that case only when the whole name is already `desktop_<body>`.

| Case the switch runs | Call names that produce it |
| --- | --- |
| `desktop_status` | `status`, `desktop_status` |
| `desktop_permissions` | `permissions`, `desktop_permissions` |
| `desktop_list_apps` | `list_apps`, `list-apps`, `desktop_list_apps` |
| `desktop_list_windows` | `list_windows`, `list-windows`, `desktop_list_windows` |
| `desktop_snapshot` | `snapshot`, `desktop_snapshot` |
| `desktop_click` | `click`, `desktop_click` |
| `desktop_type` | `type`, `desktop_type` |
| `desktop_set_value` | `set_value`, `set-value`, `desktop_set_value` |
| `desktop_press` | `press`, `desktop_press` |
| `desktop_focus` | `focus`, `desktop_focus` |
| `desktop_approve_ticket` | `approve_ticket`, `approve-ticket`, `desktop_approve_ticket` |
| `desktop_reject_ticket` | `reject_ticket`, `reject-ticket`, `desktop_reject_ticket` |
| `desktop_get_ticket` | `get_ticket`, `get-ticket`, `desktop_get_ticket` |
| `desktop_diff_snapshots` | `diff_snapshots`, `diff-snapshots`, `desktop_diff_snapshots` |
| `desktop_find_elements` | `find_elements`, `find-elements`, `desktop_find_elements` |
| `desktop_verify_state` | `verify_state`, `verify-state`, `desktop_verify_state` |
| `desktop_session_status` | `session_status`, `session-status`, `desktop_session_status` |
| `desktop_human_takeover` | `human_takeover`, `human-takeover`, `desktop_human_takeover` |

`desktop_approve_ticket` is a switch case. That case throws `unsupportedOperation` because MCP tools cannot approve tickets. [`ToolRegistry.allTools`](../Sources/LaconiqCore/Protocol/ToolRegistry.swift) does not publish that name. The other seventeen cases are the published tools. See [MCP tools](tools.md).

`tools/list` returns the published names. It does not run `canonicalizeToolName`. `list-apps` is absent from that list and still dispatches `desktop_list_apps`.

## Spellings that do not match

These call names sit next to a real tool and produce a different string. The switch takes the default case and throws `unsupportedOperation` with `Tool '<rewritten name>' is not recognized.`

| Call name | String dispatch compares | Tool it misses |
| --- | --- | --- |
| `desktop-click` | `desktop_desktop_click` | `desktop_click` |
| `desktop-list-apps` | `desktop_desktop_list_apps` | `desktop_list_apps` |
| `desktop_list-apps` | `desktop_list-apps` | `desktop_list_apps` |
| `Desktop_click` | `desktop_Desktop_click` | `desktop_click` |
| `desktop_Click` | `desktop_Click` | `desktop_click` |
| `CLICK` | `desktop_CLICK` | `desktop_click` |
| `desktop` | `desktop_desktop` | every `desktop_` case |
| `desktop_` | `desktop_` | every case |
| `desktop_click` followed by a space | that same text, space included | `desktop_click` |
| a space, then `click` | `desktop_ click` | `desktop_click` |
| `mcp/click` | `desktop_mcp/click` | `desktop_click` |
| `server__click` | `desktop_server__click` | `desktop_click` |
| `desktop__click` | `desktop__click` | `desktop_click` |
| `list--apps` | `desktop_list__apps` | `desktop_list_apps` |
| `click-` | `desktop_click_` | `desktop_click` |
| empty string | `desktop_` | every case |

`desktop-click` and `desktop_desktop_click` match each other. They miss `click` and `desktop_click`. The same shape holds for the other tools: `desktop-press` becomes `desktop_desktop_press`.

`desktop_list-apps` begins with `desktop_`, so the hyphen stays. `list-apps` does not begin with that prefix, so its hyphen becomes an underscore and it matches `desktop_list_apps`.

`desktop__click` begins with `desktop_`, so the extra underscore stays. `server__click` does not begin with that prefix, so the function adds `desktop_` and leaves `__` in place.

## Allowlist rewrite

When the filter is a `BrokerAllowlistGate`, `evaluateToolCall` runs on the engine string before dispatch. `BrokerAllowlistGate.canonicalizeToolName` in [`Sources/LaconiqCore/Governance/BrokerAllowlistGate.swift`](../Sources/LaconiqCore/Governance/BrokerAllowlistGate.swift) builds a second string for the allowlist:

1. Trim leading and trailing whitespace and newlines.
2. If the text contains `/`, keep the part after the first `/`. Otherwise, if the text contains `__`, keep the part after the first `__`.
3. Replace each `-` with `_`.
4. If the result does not begin with `desktop_`, add that prefix.

`handleToolsCall` leaves `canonicalName` as the engine string. `dispatchToolExecution` receives that string. A call can pass the allowlist and then miss the switch.

The gate reads the engine string, so both columns below already include the engine rewrite.

| Call name | Engine string, used for dispatch | Gate string, used for the allowlist |
| --- | --- | --- |
| `click` | `desktop_click` | `desktop_click` |
| `list-apps` | `desktop_list_apps` | `desktop_list_apps` |
| `desktop_click` followed by a space | `desktop_click` followed by a space | `desktop_click` |
| `desktop_list-apps` | `desktop_list-apps` | `desktop_list_apps` |
| `mcp/click` | `desktop_mcp/click` | `desktop_click` |
| `server__click` | `desktop_server__click` | `desktop_click` |
| `server__mcp/click` | `desktop_server__mcp/click` | `desktop_click` |
| `desktop-click` | `desktop_desktop_click` | `desktop_desktop_click` |

For `server__mcp/click`, the engine string still contains `/`, and the gate keeps the text after that slash. The `__` rule does not run on that same pass.

`desktop-click` stays off `desktop_click` in both strings. The engine adds `desktop_` first, and the gate then already sees a `desktop_` prefix.
