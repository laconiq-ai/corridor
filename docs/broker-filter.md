# Broker file and tools/list

LaconIQ Corridor answers `tools/list` from `ToolRegistry.allTools`. That registry holds seventeen tools, in this order:

1. `desktop_status`
2. `desktop_permissions`
3. `desktop_list_apps`
4. `desktop_list_windows`
5. `desktop_snapshot`
6. `desktop_click`
7. `desktop_type`
8. `desktop_set_value`
9. `desktop_press`
10. `desktop_focus`
11. `desktop_reject_ticket`
12. `desktop_get_ticket`
13. `desktop_diff_snapshots`
14. `desktop_find_elements`
15. `desktop_verify_state`
16. `desktop_session_status`
17. `desktop_human_takeover`

`handleToolsList` copies that array and keeps each entry whose name passes the active filter. The `tools` array in the result is those registry entries, whole, in the same order. A name that is only in the broker file is never added.

Descriptions and arguments for the seventeen tools are in [MCP tools](tools.md).

The server answers `tools/list` after `initialize`. `initialize` reports `tools.listChanged` as false, and its instruction text stays the same whether a broker file is loaded or not.

## No broker file

On `corridor mcp`, `LACONIQ_MCP_BROKER_CONTEXT` chooses the file. When that variable is unset or empty, `Sources/laconiq-corridor/main.swift` leaves the filter unset. `tools/list` returns all seventeen tools.

## A path that does not load

Any other value is a path. `BrokerContext.loadFromEnvironment` reads it before the server accepts a request. The load succeeds only when all of these are true:

- The path is a regular file owned by this user, mode `0600`, and not a symbolic link.
- The file is a non-empty JSON object.
- The object includes `tenant_id`, `space_id`, `conversation_id`, `turn_id`, `run_id`, `agent_id`, `correlation_id`, and `fencing_token`. Camel case names for those fields are accepted. `fencing_token` may be a string or a number.
- `conversation_id`, `turn_id`, `run_id`, and `correlation_id` are canonical UUIDs. `capability_id`, when present, is one too.

A failed load writes `[LACONIQ_BROKER_FATAL]` to standard error and exits. There is no `tools/list` reply.

## A file that loads

A successful load builds a `BrokerAllowlistGate` from `effective_policy` (or `effectivePolicy`) and passes that gate to the server as the filter. `handleToolsList` then keeps a tool only when `BrokerAllowlistGate.isToolAllowed` returns true for its registry name.

The policy is the copy taken at startup. The running process keeps that copy. Two checks inside the gate run again on every `tools/list`: the kill-switch file, and the number of `tools/call` requests this process has already allowed. Those are below.

`isToolAllowed` canonicalizes the registry name first. It trims, drops a prefix before `/` or `__`, turns hyphens into underscores, and adds `desktop_` when that prefix is missing. Each of the seventeen names is already in that shape, so this step leaves them unchanged. The policy then looks up that name.

## What the loaded policy keeps

The policy object is read from the broker file with `JSONDecoder`. These fields decide membership.

`kill_switch_engaged` and `killSwitchEngaged` are a boolean, a number used as a boolean, or the strings `true` and `false`. When the value is true, every name is rejected. `tools/list` returns `"tools": []`. The allowlist is not consulted.

`per_turn_call_budget` and `perTurnCallBudget` are an integer or an integer string. A missing value is 32. A value below 1 is stored as 1. While the process has allowed fewer calls than that number, `tools/list` still follows the allowlist. `tools/list` leaves the count unchanged. Each allowed `tools/call` adds one. When the count reaches the budget, the next `tools/list` returns `"tools": []`, including names the allowlist still contains.

The name list is an `allowlist` array of strings. When `allowlist` is absent, `allowed_tools` is used, then `allowedTools`. A non-string entry makes that array unreadable, so the names in it are skipped.

Each value in `tools` has to be a JSON object. One value that is not an object drops the whole `tools` object. An empty name list, or a skipped name list, is replaced by the remaining `tools` keys. A key in `tools` also keeps its tool when an explicit allowlist omits that key, for the two spellings below that read the `tools` object.

For a registry name, the policy keeps the tool when the allowlist contains any of these:

- the full name, such as `desktop_list_apps`
- the name with `desktop_` removed, such as `list_apps`
- that shorter name with underscores written as hyphens, such as `list-apps`

It also keeps the tool when `tools` has a key equal to the full name or the name with `desktop_` removed. A hyphenated `tools` key matches the registry name when the allowlist was taken from those keys, because the key is then an allowlist entry. With a non-empty explicit allowlist, a hyphenated `tools` key does not match the registry name.

Matching is case-sensitive. Entries are not trimmed. The same rule is applied independently to each of the seventeen names.

This policy:

```json
{
  "kill_switch_engaged": false,
  "per_turn_call_budget": 4,
  "allowlist": ["desktop_status", "click", "list-apps", "set-value"],
  "tools": {
    "desktop_focus": {"enabled": true},
    "find_elements": {},
    "diff-snapshots": {"enabled": true}
  }
}
```

keeps six tools, in registry order: `desktop_status`, `desktop_list_apps`, `desktop_click`, `desktop_set_value`, `desktop_focus`, `desktop_find_elements`. `desktop_status` matches the full name. `click`, `list-apps`, and `set-value` match the shorter allowlist spellings. `desktop_focus` and `find_elements` match `tools` keys. `diff-snapshots` is a hyphenated `tools` key beside a non-empty allowlist, so `desktop_diff_snapshots` stays out. The other registry names stay out. `allowed_tools` is not read here, because `allowlist` is present.

When `effective_policy` is missing, the policy is an empty allowlist, an empty `tools` object, the kill switch off, and a budget of 32. Every name fails the allowlist check. `tools/list` returns `"tools": []`.

## Kill-switch file

Loading the broker file installs the gate, and the gate checks a kill-switch file on every `tools/list`. `LACONIQ_KILL_SWITCH_FILE`, when set, is that path. Otherwise the path is `kill_switch` inside `laconiq-corridor-<user id>` under `TMPDIR`, or under `/tmp` when `TMPDIR` is unset. The user id is the process owner's numeric id.

While that file exists, `tools/list` returns `"tools": []`. Removing the file makes the next `tools/list` use the allowlist again. With `LACONIQ_MCP_BROKER_CONTEXT` unset or empty, this file is not applied to `tools/list`.
