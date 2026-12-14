# Broker kill switch

LaconIQ Corridor turns this switch on for an mcp launch that has loaded a broker file. While the switch is on, `tools/list` removes every tool name in the registry.

An mcp launch is a process whose first argument is `mcp`, or whose arguments include `--mcp`. The typed command is `corridor mcp`.

## What turns it on

The switch lives on `BrokerAllowlistGate`. `Sources/laconiq-corridor/main.swift` builds that gate when `LACONIQ_MCP_BROKER_CONTEXT` is a non-empty path and the broker file loads. The gate's policy is the `effective_policy` object from that file (`effectivePolicy` is the other spelling), copied once at startup. The running process keeps that copy. `handleToolsList` in `Sources/LaconiqCore/Protocol/MCPServerEngine.swift` keeps a registry entry only when `isToolAllowed` returns true for its name.

With `LACONIQ_MCP_BROKER_CONTEXT` unset or empty, the launch installs no gate. `tools/list` returns the full registry, and the two checks below stay unused.

`isToolAllowed` turns the switch on when either check below is true. The file is tested first. Either one rejects every name before the allowlist and before the per-turn call budget.

### Policy flag

Inside the loaded policy, `kill_switch_engaged` is read first. `killSwitchEngaged` is read when the first field is missing or is not one of the values below.

The values are a JSON boolean, a JSON number, or the strings `true` and `false`. JSON `true` turns the switch on. JSON `false` leaves this check off. A JSON number is read as a boolean: zero leaves this check off, and any other number turns it on. The strings that count are exactly `true` and `false`.

`kill_switch_engaged` wins when it has one of those values, including `false`. A missing policy object, or a missing flag, leaves this check off.

The process reads this flag at startup. A new value in the broker file is picked up the next time the process starts.

### Kill-switch file

The gate's `KillSwitchController` is built with no custom path and no context checker, and the mcp launch never calls `engage`. The in-memory flag stays off. The check that remains is whether the kill-switch path exists.

`LACONIQ_KILL_SWITCH_FILE`, when set to a non-empty string, is that path. Otherwise the path is `kill_switch` inside `laconiq-corridor-<user id>` under `TMPDIR`, or under `/tmp` when `TMPDIR` is unset. The user id is the process owner's numeric id.

The switch is on while that path exists. The contents are not read. This check runs again on every `tools/list`. Removing the path turns this check off for the next list. The policy flag stays at the value loaded at startup.

## Tool names it removes

While the switch is on, `tools/list` answers with `"tools": []`. The names removed are the seventeen entries in `ToolRegistry.allTools`, in registry order:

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

A `tools/call` for any of these names is refused with `KILL_SWITCH_ENGAGED`. The message is `The kill switch is on (<reason>). Desktop actions are stopped. Next: remove the kill switch file or clear kill_switch_engaged in the broker file, then retry.` When the kill-switch file exists, the reason is `Kill switch engaged via file: <path>`. When the file is absent and the policy flag is on, the reason is `policy flag kill_switch_engaged=true`.
