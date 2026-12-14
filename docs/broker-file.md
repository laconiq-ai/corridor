# Broker context file

LaconIQ Corridor reads `LACONIQ_MCP_BROKER_CONTEXT` when `laconiq-corridor mcp` or `laconiq-corridor --mcp` starts. The variable is optional. That launch ends in one of three ways: the variable is unset, it names a valid file, or it names an invalid file. Other commands leave the variable unread.

## Unset

Leave `LACONIQ_MCP_BROKER_CONTEXT` unset, or set it to an empty string. The MCP server starts with no broker file and no account. No allowlist gate is installed. `tools/list` returns the full tool registry. Tool calls run without a broker kill switch, allowlist, or per-turn budget, and the kill-switch file stays unused.

Audit events on this launch use the operator defaults: tenant `system_operator`, space `operator_space`, conversation `operator_session`, turn `0`, run `0`, and agent `operator`. The correlation id is the event id. The fencing token is absent. An approved ticket replay for click, type, set-value, press, and focus carries no broker caller id and no broker space id.

## A valid file

Set `LACONIQ_MCP_BROKER_CONTEXT` to the path of one JSON file. The launch trims leading and trailing whitespace, expands a leading `~`, and standardizes the path before it opens the file. A valid file is a regular file owned by the user id of this process, with mode `0600`. The same owner, type, and mode checks run again on the opened descriptor. The file is non-empty and contains one JSON object.

These fields are required. Each name may be snake_case or camelCase, and each string must be non-empty:

- `tenant_id`
- `space_id`
- `conversation_id`
- `turn_id`
- `run_id`
- `agent_id`
- `correlation_id`
- `fencing_token`

`fencing_token` may be a string or a JSON number. A number is kept as its numeric text. `conversation_id`, `turn_id`, `run_id`, and `correlation_id` must be canonical UUIDs: 36 characters in the form 8-4-4-4-12, hyphens between the groups, and hexadecimal digits in the groups. Uppercase and lowercase hex both pass.

`capability_id`, `runner_id`, `database_url`, `version`, and `effective_policy` are optional. When `capability_id` is present it must be a canonical UUID as well. When `version` is absent, or is not an integer, the version is `1`. When `effective_policy` is absent, or is not an object, the policy is kill switch off, a per-turn call budget of 32, an empty allowlist, and no tool map.

An `effective_policy` object may set `kill_switch_engaged`, `per_turn_call_budget`, `allowlist`, and `tools`, in snake_case or camelCase. `allowed_tools` is accepted when `allowlist` is absent. A budget below 1 is raised to 1. An empty allowlist takes the keys of `tools`. A tool is permitted when its name is in the allowlist or is a key in `tools`. The check accepts the name with or without a `desktop_` prefix, and an allowlist entry may use hyphens where the tool name uses underscores.

A valid file loads and the MCP server starts with the allowlist gate on that policy. `tools/list` includes a tool when the policy permits it, the kill switch is off, and the calls made so far are still under the per-turn budget. The gate denies every tool while `kill_switch_engaged` is true, and also while the kill-switch file is present. A refused tool call returns `KILL_SWITCH_ENGAGED`, `TOOL_NOT_ALLOWLISTED`, or `CALL_BUDGET_EXHAUSTED`. Each allowed call counts toward the budget.

Audit events record the identity fields from the file, including the fencing token. An approved ticket replay for click, type, set-value, press, and focus passes `conversation_id` as the caller and `space_id` as the space.

```json
{
  "tenant_id": "tenant-1",
  "space_id": "space-1",
  "conversation_id": "11111111-1111-4111-8111-111111111111",
  "turn_id": "22222222-2222-4222-8222-222222222222",
  "run_id": "33333333-3333-4333-8333-333333333333",
  "agent_id": "agent-1",
  "correlation_id": "44444444-4444-4444-8444-444444444444",
  "fencing_token": "7",
  "version": 1,
  "effective_policy": {
    "kill_switch_engaged": false,
    "per_turn_call_budget": 32,
    "allowlist": ["desktop_snapshot", "desktop_click"]
  }
}
```

The file mode is `0600`:

```sh
chmod 600 /path/to/broker.json
```

## An invalid file

When `LACONIQ_MCP_BROKER_CONTEXT` is set to a non-empty value and the file cannot be loaded, startup stops before the MCP server reads input. Standard error gets one line, `[LACONIQ_BROKER_FATAL]` followed by the load error, and the process exits `1`. That line is also listed in [Blocked launch](troubleshooting.md).

Startup stops in any of these cases:

- The path is missing or cannot be read.
- The path is a symbolic link.
- The path is not a regular file.
- The owner is a different user id than this process.
- The mode is other than `0600`.
- The file cannot be opened, or the opened descriptor fails the regular-file, owner, or `0600` check.
- The read fails, or the file is empty.
- The contents are not one JSON object.
- A required identity field is missing or empty, or `fencing_token` is missing.
- `conversation_id`, `turn_id`, `run_id`, or `correlation_id` is not a canonical UUID. A set `capability_id` has to pass that same check. The error code is `mcp_broker_unattributable`, and the message names the fields that failed. The accepted value is the canonical UUID. A text id shaped `run_` plus 32 hex digits fails this check.

Every case in that list except the UUID check uses `mcp_broker_unavailable`. A value that is only whitespace still enters this path, because the launch treats it as set. After trimming, the loader reports that `LACONIQ_MCP_BROKER_CONTEXT` is not set or empty, writes `[LACONIQ_BROKER_FATAL]`, and exits `1`.

Repair the file, or unset `LACONIQ_MCP_BROKER_CONTEXT`, and start `laconiq-corridor mcp` again.
