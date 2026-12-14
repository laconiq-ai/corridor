# Hints

People read **LaconIQ Corridor**.

`tools/list` returns `ToolRegistry.allTools` from `Sources/LaconiqCore/Protocol/ToolRegistry.swift`. Each entry is an `MCPTool`. The registry sets `readOnlyHint` and `destructiveHint` on every tool. Both are booleans, and both names are the JSON keys on the tool object, next to `name`, `description`, and `inputSchema`.

`MCPServerEngine.handleToolsList` encodes that array with `JSONEncoder`. A nil optional is omitted. `MCPTool` also has `idempotentHint` and `openWorldHint`. The registry leaves both nil, so a `tools/list` entry has neither key.

The seventeen tools are in registry order.

| Tool | `readOnlyHint` | `destructiveHint` |
| --- | --- | --- |
| `desktop_status` | true | false |
| `desktop_permissions` | true | false |
| `desktop_list_apps` | true | false |
| `desktop_list_windows` | true | false |
| `desktop_snapshot` | true | false |
| `desktop_click` | false | true |
| `desktop_type` | false | true |
| `desktop_set_value` | false | true |
| `desktop_press` | false | true |
| `desktop_focus` | false | false |
| `desktop_reject_ticket` | false | false |
| `desktop_get_ticket` | true | false |
| `desktop_diff_snapshots` | true | false |
| `desktop_find_elements` | true | false |
| `desktop_verify_state` | true | false |
| `desktop_session_status` | true | false |
| `desktop_human_takeover` | false | false |

Ten tools set `readOnlyHint` to true and `destructiveHint` to false: `desktop_status`, `desktop_permissions`, `desktop_list_apps`, `desktop_list_windows`, `desktop_snapshot`, `desktop_get_ticket`, `desktop_diff_snapshots`, `desktop_find_elements`, `desktop_verify_state`, and `desktop_session_status`.

Four tools set `readOnlyHint` to false and `destructiveHint` to true: `desktop_click`, `desktop_type`, `desktop_set_value`, and `desktop_press`.

Three tools set both to false: `desktop_focus`, `desktop_reject_ticket`, and `desktop_human_takeover`.

Arguments for each tool are in [MCP tools](tools.md).
