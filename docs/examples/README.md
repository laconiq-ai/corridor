# Tool examples

People read LaconIQ Corridor.

The server name is `laconiq-corridor`. The command is `corridor`. The page is https://corridor.laconiq.ai. Local use is free, with no account and no monthly cap.

Each page is one tool from `ToolRegistry.allTools` (`Sources/LaconiqCore/Protocol/ToolRegistry.swift`). Argument names, types, required lists, bounds, and hints are that registry. A gated tool shows the approval call and the retry. Result names are the JSON the server places in `result.content[0].text`. Numbers, names, and digests in the results are samples.

`corridor mcp` speaks newline-delimited JSON-RPC 2.0 on stdin and stdout. A call has this shape:

```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "method": "tools/call",
  "params": {
    "name": "<tool>",
    "arguments": {}
  }
}
```

The reply sets `isError` to false for a finished call, including a call that returns `approval_required`. The tool body is a JSON string on `result.content[0].text`. A failed call sets `isError` to true and puts `ok` false with `error.code` and `error.message` in that string.

Click, type, set value, press, and focus return `approval_required` and a ticket id. A person runs `corridor approve <ticketId>` in a terminal, then the same call is sent again with `approval_ticket`. The ticket is single-use. This server cannot approve its own tickets. Destructive shortcuts stay blocked.

The samples share TextEdit, pid 412, window `w-1842`, and ref `@s1:e2` where the tool takes a ref. Press uses the synthetic ref `@press:412`. Each mutating tool has its own ticket id.

## Tools

- [`desktop_status`](desktop_status.md) — Show platform, CPU architecture, OS version, and whether accessibility control is trusted.
- [`desktop_permissions`](desktop_permissions.md) — Check whether accessibility control is trusted. promptIfNeeded defaults to false. Set it true to ask macOS to show the system prompt when control is not trusted.
- [`desktop_list_apps`](desktop_list_apps.md) — List running applications that have a localized name, with PID, bundle ID, the active flag, and the hidden flag.
- [`desktop_list_windows`](desktop_list_windows.md) — List on-screen windows at layer 0 that are at least 10 points wide and tall, with title, owner name, PID, and bounds.
- [`desktop_snapshot`](desktop_snapshot.md) — Capture one application's accessibility tree, bounded by depth and element count, and store @ref IDs for the session.
- [`desktop_click`](desktop_click.md) — Press an element with AXPress or AXConfirm. No pointer click is sent. When approval is required, this returns a ticket instead of pressing.
- [`desktop_type`](desktop_type.md) — Type text into an element when typing is enabled. clearFirst clears the field first. When approval is required, this returns a ticket instead of typing.
- [`desktop_set_value`](desktop_set_value.md) — Set an element's accessibility value without sending keystrokes. When approval is required, this returns a ticket instead of writing.
- [`desktop_press`](desktop_press.md) — Send one key combo to the named application. When window is set, that window must be focused. The combo is not sent to other apps. When approval is required, this returns a ticket instead of pressing.
- [`desktop_focus`](desktop_focus.md) — Set the accessibility focused attribute on an element. When approval is required, this returns a ticket instead of focusing.
- [`desktop_reject_ticket`](desktop_reject_ticket.md) — Reject a pending approval ticket so it cannot be used.
- [`desktop_get_ticket`](desktop_get_ticket.md) — Read a ticket's id, action, ref, role, status, target digest, arguments digest, and expiry. Typed text and field values are not included.
- [`desktop_diff_snapshots`](desktop_diff_snapshots.md) — Capture a snapshot and compare it with the previous snapshot of that app in this process. Reports added, removed, and modified elements. The first capture has no prior snapshot.
- [`desktop_find_elements`](desktop_find_elements.md) — Capture a snapshot and return elements that match every filter that is set. A text filter must appear in both the title and the description. The response is the matches, not the whole tree.
- [`desktop_verify_state`](desktop_verify_state.md) — Compare a stored locator with the live element. expected_role is checked against the stored role. expected_value and expected_desc are not compared to live text. Outcomes are confirmed, not_completed, or outcome_unknown.
- [`desktop_session_status`](desktop_session_status.md) — Read the session control state (available, agent_locked, human_takeover, or suspended) and the lock holder.
- [`desktop_human_takeover`](desktop_human_takeover.md) — initiate pauses mutating actions until release. release resumes them and can store a checkpoint.
