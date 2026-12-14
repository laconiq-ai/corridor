# Allowlist names

People read **LaconIQ Corridor**.

`BrokerAllowlistGate` rewrites a tool name for the allowlist check. This rewrite does not change the name dispatch sees.

The gate is installed when `corridor mcp` loads a broker file from `LACONIQ_MCP_BROKER_CONTEXT`. The loaded effective policy is passed to `BrokerAllowlistGate`, and that object is the server's tool filter. The gate is present only when that variable names a file that loads.

## How the gate rewrites a name

`BrokerAllowlistGate.canonicalizeToolName` in `Sources/LaconiqCore/Governance/BrokerAllowlistGate.swift` returns a new string. The string it was given stays as it was.

The steps run in this order:

1. Trim spaces, tabs, and newlines from both ends. Characters in the middle stay.
2. If the remaining text contains `/`, keep the part after the first `/`. A `__` in that part stays.
3. If there was no `/` and the remaining text contains `__`, keep the part after the first `__`. A later `__` stays.
4. Replace every `-` with `_`.
5. If the result does not already start with `desktop_`, add `desktop_` at the front. The prefix check is case-sensitive and runs after hyphens become underscores. `desktop-click` becomes `desktop_click`, and the prefix check then sees `desktop_` and leaves that string as it is.

| Name given to the gate | Name used for the allowlist |
| --- | --- |
| `click` | `desktop_click` |
| `  click` | `desktop_click` |
| `desktop_click` | `desktop_click` |
| `desktop-click` | `desktop_click` |
| `get-ticket` | `desktop_get_ticket` |
| `desktop_get-ticket` | `desktop_get_ticket` |
| `mcp/get-ticket` | `desktop_get_ticket` |
| `mcp/server/get-ticket` | `desktop_server/get_ticket` |
| `server__click` | `desktop_click` |
| `server__inner__click` | `desktop_inner__click` |
| `mcp/server__click` | `desktop_server__click` |

A name that ends at the first slash, such as `mcp/`, leaves an empty remainder. The prefix step then produces `desktop_`.

`isToolAllowed` and `evaluateToolCall` both call this function, then pass the result to `EffectivePolicy.isToolAllowed`. The kill switch and the per-turn call budget are checked first. Those denials return before the rewrite.

The policy accepts the rewritten name when the allowlist contains that full name, the same name with `desktop_` removed, or that shorter name with each `_` written as `-`. A key in `tools` matches the full rewritten name, or that name with `desktop_` removed. A hyphenated `tools` key matches when it is also an allowlist entry. That happens when the allowlist was taken from the `tools` keys. With a non-empty explicit allowlist, a hyphenated `tools` key stays unmatched. Matching is case-sensitive. For rewritten `desktop_get_ticket`, allowlist entries `desktop_get_ticket`, `get_ticket`, and `get-ticket` permit the call, and `tools` keys `desktop_get_ticket` and `get_ticket` permit it.

When the rewritten name is absent, `evaluateToolCall` returns `TOOL_NOT_ALLOWLISTED` and quotes the name that was passed in. On `tools/call` that quoted name is the name dispatch sees.

An allowed decision carries the rewritten name as `canonicalName`. `handleToolsCall` matches `.allowed` and continues with the engine name.

## The name dispatch sees

`handleToolsCall` reads `params.name` and runs `MCPServerEngine.canonicalizeToolName`. That function is separate from the gate. A name that already starts with `desktop_` is kept character for character. Any other name has each `-` replaced with `_`, and then `desktop_` is added. Surrounding whitespace, slashes, and `__` stay in that result.

The engine stores that string as `canonicalName`. `evaluateToolCall` receives it. `dispatchToolExecution` switches on the same `canonicalName`. The gate builds the allowlist string from a copy. The copy can differ. `canonicalName` stays the value the engine stored, so this rewrite does not change the name dispatch sees.

| `params.name` | Name dispatch sees | Name the allowlist check uses |
| --- | --- | --- |
| `desktop_click` | `desktop_click` | `desktop_click` |
| `get-ticket` | `desktop_get_ticket` | `desktop_get_ticket` |
| `click` followed by a space | `desktop_click` followed by a space | `desktop_click` |
| `mcp/get-ticket` | `desktop_mcp/get_ticket` | `desktop_get_ticket` |
| `server__click` | `desktop_server__click` | `desktop_click` |
| `desktop_get-ticket` | `desktop_get-ticket` | `desktop_get_ticket` |

`desktop_get-ticket` already starts with `desktop_`, so dispatch keeps the hyphen. The gate turns that hyphen into an underscore before the allowlist lookup. The switch has a case for `desktop_get_ticket` and no case for `desktop_get-ticket`. An allowlist entry can permit the call while dispatch still misses every case. A name the switch accepts is looked up under the rewritten string.

Leading spaces on `params.name` are prefixed by the engine before the gate trims. `  click` is `desktop_  click` for both dispatch and the allowlist check, because the spaces sit after `desktop_`.

`tools/list` asks `isToolAllowed` for each registry name and keeps that registry `name` on every tool it returns. The seventeen registry names already use `desktop_` and underscores, so the rewrite leaves each of them unchanged. Those names are in [MCP tools](tools.md).
