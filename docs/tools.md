# MCP tools

LaconIQ Corridor publishes seventeen tools from `ToolRegistry.allTools`. Names, descriptions, and arguments below are that registry. Examples use the schema fields. `session_id` defaults to `default` where the schema says so. Every schema sets `additionalProperties` to false.

On the MCP launch, `desktop_click`, `desktop_type`, `desktop_set_value`, `desktop_press`, and `desktop_focus` return `approval_required` until a person runs `corridor approve`. See [Approval](approval.md).

## 1. desktop_status

Show system platform, architecture, OS version, and accessibility daemon status. Read-only. No arguments.

```json
{}
```

On macOS, `MacOSAccessibilityDriver` sets `architecture` from the compiled CPU architecture (`arm64` on Apple silicon, `x86_64` on Intel).

## 2. desktop_permissions

Check macOS accessibility permissions status, with optional system prompt guidance. Read-only.

`promptIfNeeded` is a boolean. If true, and permissions are not granted, the server triggers the system accessibility prompt. It is optional.

```json
{"promptIfNeeded": true}
```

## 3. desktop_list_apps

List all currently active and running graphical applications with PID and bundle ID. Read-only. No arguments.

```json
{}
```

## 4. desktop_list_windows

List all visible on-screen application windows with titles, PIDs, and geometry bounds. Read-only. No arguments.

```json
{}
```

## 5. desktop_snapshot

Capture the accessibility hierarchy of an application and generate bounded, stable `@ref` IDs. Read-only. Required: `app` (localized name, bundle ID, or numeric PID).

Optional: `skeleton` (boolean, default false; filter out non-actionable intermediate groups), `max_depth` (integer, default 12, maximum 50), `max_elements` (integer, default 1000, minimum 1, maximum 1000), `window` (optional window ID to capture a single window), `session_id`.

```json
{"app": "Example", "max_depth": 12, "session_id": "default"}
```

## 6. desktop_click

Perform a native accessibility click/press on an element by its `@ref` ID. Mutating. Required: `ref`.

On macOS the driver tries `AXPress`, then `AXConfirm`. If neither works, it refuses a coordinate pointer click.

Optional: `headed` (boolean, default false; recorded on the approval ticket), `approval_ticket`, `session_id`.

```json
{"ref": "@s1:e2", "headed": false, "approval_ticket": "TICKET", "session_id": "default"}
```

## 7. desktop_type

Focus and type text into an editable element by its `@ref` ID. Mutating. Required: `ref`, `text`.

Optional: `clearFirst` (boolean; clears existing field contents before typing), `approval_ticket`, `session_id`.

```json
{"ref": "@s1:e2", "text": "hello", "clearFirst": false}
```

## 8. desktop_set_value

Set element value directly via accessibility attribute without keyboard typing. Mutating. Required: `ref`, `value`.

Optional: `approval_ticket`, `session_id`.

```json
{"ref": "@s1:e2", "value": "hello"}
```

## 9. desktop_press

Send a keyboard shortcut combination bound strictly to a target application and window (no unconstrained broadcast). Mutating. Required: `combo`, `app`.

`combo` is a key shortcut such as `cmd+c`, `return`, or `tab`. `app` is a target application name or PID. Optional: `window` (window title or ID), `approval_ticket`.

```json
{"combo": "cmd+c", "app": "Example", "window": "Untitled"}
```

Blocked combos never run. The list is in [Guardrails](guardrails.md).

## 10. desktop_focus

Set accessibility focus on an element by its `@ref` ID. Mutating. Required: `ref`.

Optional: `approval_ticket`, `session_id`. On the first call without a ticket, `desktop_focus` (and `corridor focus <refId>`) returns `approval_required`. After a person runs `corridor approve <ticketId>`, retry with `approval_ticket` (or `--approval-ticket <ticketId>` on the CLI).

```json
{"ref": "@s1:e2", "approval_ticket": "TICKET", "session_id": "default"}
```

## 11. desktop_reject_ticket

Reject a pending approval ticket, permanently invalidating it. Required: `ticket_id`.

Optional: `rejected_by` (person rejecting), `reason`.

```json
{"ticket_id": "TICKET", "reason": "Wrong control"}
```

## 12. desktop_get_ticket

Inspect the details, target digest, arguments digest, and status of an approval ticket. Read-only. Required: `ticket_id`.

```json
{"ticket_id": "TICKET"}
```

## 13. desktop_diff_snapshots

Compute structured element delta between previous and current application snapshots (added, removed, modified). Read-only. Required: `app` (name, PID, or bundle ID). Optional: `session_id`.

```json
{"app": "Example"}
```

The first capture for an app has no prior snapshot. The summary is `First snapshot captured for '<app>' (<count> elements). No prior snapshot to diff against.` `added_elements`, `removed_ref_ids`, and `modified_elements` are empty in that result.

## 14. desktop_find_elements

Capture a snapshot and return elements that match every filter that is set. Read-only. Required: `app`.

Optional: `role`, `text` (must match both title and description when set), `value`, `identifier`, `limit` (integer, default 25, minimum 1, maximum 200), `session_id`.

```json
{"app": "Example", "role": "AXButton", "limit": 25}
```

## 15. desktop_verify_state

Compare a stored `@ref` locator against the live accessibility element. Read-only. Required: `ref`.

Optional: `expected_role`, `expected_value`, `expected_desc`, `session_id`. When `expected_role`, `expected_value`, or `expected_desc` is set, it is checked case-insensitively against the live element, and a missing locator returns `not_completed`. Value matching is refused on protected secure fields (`[PROTECTED_SECURE_FIELD]`). When all three `expected_*` parameters are omitted, a missing or dismissed element returns `confirmed` (`absent`).

```json
{"ref": "@s1:e2", "expected_role": "AXTextField", "expected_value": "Hello"}
```

## 16. desktop_session_status

Inspect session control state (`available`, `agent_locked`, `human_takeover`) and lock holder. Read-only. Optional: `session_id` (default `default`).

```json
{"session_id": "default"}
```

## 17. desktop_human_takeover

Initiate or release human operator takeover, pausing or resuming agent execution. Required: `action` (`initiate` or `release`).

Optional: `operator_id`, `reason`, `checkpoint` (state checkpoint on release), `session_id`.

```json
{"action": "initiate", "operator_id": "ada", "reason": "Checking the dialog", "session_id": "default"}
```

If `operator_id` is omitted, the server uses `human_operator`. The dispatch also accepts `takeover` as an alias of `initiate`.

## Opt-in `--profile commander` tools (`LaconiqCommander`)

When launched with `--profile commander --allow-root <dir>`, `MCPServerEngine` appends the 14 jailed filesystem (`fs_read`, `fs_stat`, `fs_list`, `fs_search`, `fs_write`, `fs_edit`), managed process/PTY (`proc_start`, `proc_stdin`, `proc_status`, `proc_list`, `proc_kill`), screenshot (`desktop_screenshot`), and clipboard (`desktop_clipboard_read`, `desktop_clipboard_write`) tools. None of these tools are registered in the default `accessibility` profile. Full schemas and guardrails are in [Commander profile](commander.md).
