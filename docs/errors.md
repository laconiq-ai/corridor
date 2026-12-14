# Errors

LaconIQ Corridor puts a string code on a failed command or tool call. This page lists the codes the program returns, and the next step for each. A name that exists only in source, and is never written into `code` or `error_code`, is not listed.

A terminal failure prints JSON with `code`, `error_code`, `message`, and `exit_code`. When the service code is `APP_NOT_FOUND`, the CLI sets `code` to `NOT_FOUND` and leaves `error_code` as `APP_NOT_FOUND`. Every other CLI failure uses the same string in both fields.

An MCP tool failure is a tool result with `isError` true. The same string is in `error.code` and `error_code`. Protocol failures use the integer `error.code` values at the bottom of this page. They are not the string codes.

Many of those messages end with `Next:`. Do that. The steps below are those instructions.

## Accessibility is a status

`corridor status`, `corridor doctor`, and `corridor permissions` do not return an error code when Accessibility is off. The JSON envelope is still `ok` true, `accessibility` is `denied`, and the process exits `4`. `corridor permissions` includes guidance: turn on the app that starts LaconIQ Corridor under **System Settings → Privacy & Security → Accessibility**, then retry. `corridor permissions --prompt` asks macOS to show the prompt.

## Waiting for a person

`approval_required` is a `status`, not an `error_code`. Click, type, set-value, press, and focus on the MCP launch return it inside a tool result (`isError` false, `ok` false) and do not perform the action. A terminal command does the same and exits `5`.

A person runs `corridor approve <ticketId>` in a terminal, then retries the same action with `approval_ticket` set to that id. MCP tools cannot approve tickets. `desktop_approve_ticket` returns `UNSUPPORTED_OPERATION`. The ticket is single-use and lasts 15 minutes, the same window as an element locator. Details are in [Approval](approval.md).

## String codes

| Code | Next step |
| --- | --- |
| `ACTION_FAILED` | CLI exit `1`. Read the reason. If the screen changed, snapshot again, then retry. |
| `ACTION_MISMATCH` | CLI exit `2`. Retry the action the ticket was approved for, or run the action you want and approve that new ticket. |
| `AMBIGUOUS_APP_NAME` | CLI exit `2`. Run `corridor list-apps` and pass the PID or bundle id. |
| `APP_NOT_FOUND` | CLI exit `3`, with CLI `code` `NOT_FOUND`. Open the app, or run `corridor list-apps` and pass a listed PID or bundle id. |
| `AUDIT_RECORDING_FAILED` | MCP only. The audit file is `$TMPDIR/laconiq-corridor-<uid>/audit.jsonl` (`/tmp` when `TMPDIR` is unset). If the message says the action was not run, fix that directory so this user can write it, then start again. If `uncertain_outcome` is true, the desktop action already ran. Check the screen. Do not retry until you know whether it already happened. |
| `CALL_BUDGET_EXHAUSTED` | MCP, and only when `LACONIQ_MCP_BROKER_CONTEXT` installed a broker gate. The running process does not clear this count. Start `corridor mcp` again, or raise the budget in that broker file, then retry. |
| `CALLER_SCOPE_MISMATCH` | CLI exit `2`. Retry from the same caller that created the ticket. |
| `DESTRUCTIVE_SHORTCUT_BLOCKED` | CLI exit `1`. Choose a shortcut that does not quit, close, or force-quit, then retry. The blocked list is in [Guardrails](guardrails.md). |
| `ELEMENT_NOT_FOUND` | CLI exit `3`. Capture a fresh snapshot, then retry with a new ref. |
| `HUMAN_TAKEOVER_ACTIVE` | CLI exit `1`. A person holds the session. Run `corridor release-takeover --session <sessionId>`, then retry. |
| `INSECURE_STORAGE` | CLI exit `4`. Replace the storage directory so this user owns it and its mode is `0700`, then retry. |
| `INTERNAL_ERROR` | CLI exit `1`. Retry the command. If it keeps failing, quit and start `corridor` again. This is also the code when no accessibility driver is available, and when a driver failure has no code of its own. In that case the message text can start with `UNVERIFIED:` or `UNSUPPORTED_INPUT_MODE:`. Run LaconIQ Corridor on a Mac. If a click has no native accessibility action, pick another element from a fresh snapshot. |
| `INVALID_ARGUMENTS` | CLI only, exit `2`. The command line is missing a value or names an unknown command. Pass the missing argument. `corridor` with no arguments prints usage and exits `2` without this JSON code. |
| `INVALID_KEY_COMBO` | CLI exit `2`. Use a combo such as `cmd+c`, `return`, or `tab`. |
| `INVALID_PARAMETER` | CLI exit `2`. Correct the named parameter and retry. For session control, `action` must be `initiate` or `release`. |
| `INVALID_SESSION_ID` | CLI exit `2`. Use letters, numbers, `-` or `_`, and at most 64 characters. |
| `INVALID_STATUS_TRANSITION` | CLI exit `2`. Run `corridor ticket <ticketId>` and follow the status it shows. |
| `KILL_SWITCH_ENGAGED` | MCP, and only when a broker gate is installed. Desktop actions are stopped. Remove the kill switch file or clear `kill_switch_engaged` in the broker file, then retry. The default file is `$TMPDIR/laconiq-corridor-<uid>/kill_switch`. `LACONIQ_KILL_SWITCH_FILE` replaces that path when set. A launch without `LACONIQ_MCP_BROKER_CONTEXT` does not apply this gate. |
| `LOCATOR_EXPIRED` | CLI exit `3`. Locators last 15 minutes. Capture a fresh snapshot, then retry. |
| `LOCK_ACQUISITION_FAILED` | CLI exit `1`. Retry. If it keeps failing, stop the other process using that ticket file. |
| `MISSING_ARGUMENT` | CLI exit `2`. Pass the argument named in the message and retry. `press` needs both a combo and an app. |
| `NOT_FOUND` | CLI `code` only, exit `3`, when `error_code` is `APP_NOT_FOUND`. Same step as `APP_NOT_FOUND`. MCP does not return `NOT_FOUND`. |
| `PILOT_KEYBOARD_DISABLED` | CLI exit `1`. Keyboard input is off on this launch. Start `corridor mcp`, where typing is on, or pass `--enable-keyboard` (`--allow-physical-keyboard` and `-k` do the same). `set-value` writes the accessibility value without keystrokes. `LACONIQ_ALLOW_KEYBOARD=1` also turns the terminal keyboard path on. Destructive shortcuts stay blocked. |
| `SERIALIZATION_ERROR` | CLI exit `1`. Retry the command. When the reason is the ticket id, use 1 to 64 characters of letters, numbers, `-`, or `_`. |
| `SESSION_EXPIRED` | CLI exit `3`. Sessions last 15 minutes. Capture a fresh snapshot, then retry. |
| `SESSION_NOT_FOUND` | CLI exit `3`. Capture a snapshot in that session, then retry. |
| `SESSION_SCOPE_MISMATCH` | CLI exit `2`. Retry in the session that created the ticket. |
| `SPACE_SCOPE_MISMATCH` | CLI exit `2`. Retry with the same broker file, or unset `LACONIQ_MCP_BROKER_CONTEXT` and start again. |
| `STORAGE_IO_ERROR` | CLI exit `1`. Free disk space, confirm this user can write the temporary directory, then retry. |
| `STORAGE_PERMISSION_DENIED` | CLI exit `4`. Make the directory mode `0700` and the files mode `0600`, owned by this user, then retry. A symbolic link is refused. |
| `TAMPERED_ARGUMENTS_DIGEST` | CLI exit `1`. Reject this ticket and run the action again to get a new one. |
| `TAMPERED_TARGET_DIGEST` | CLI exit `1`. Reject this ticket and run the action again to get a new one. |
| `TARGET_MISMATCH` | CLI exit `2`. Retry with the same ref the ticket was created for. |
| `TARGET_VERIFICATION_FAILED` | CLI exit `3`. Capture a fresh snapshot, then retry the action. |
| `TICKET_ALREADY_CONSUMED` | CLI exit `1`. That ticket was already used. Run the action again, then approve the new ticket. |
| `TICKET_EXPIRED` | CLI exit `5`. Tickets last 15 minutes. Run the action again, then approve the new ticket. |
| `TICKET_INVALIDATED` | CLI exit `1`. Run the action again to create a new ticket. |
| `TICKET_NOT_APPROVED` | CLI exit `5`. A person runs `corridor approve <ticketId>`, then retry with `approval_ticket`. |
| `TICKET_NOT_FOUND` | CLI exit `3`. Check the id. If it expired, run the action again. |
| `TICKET_REJECTED` | CLI exit `1`. Run the action again if it should still happen. |
| `TOOL_NOT_ALLOWLISTED` | MCP, and only when a tool filter or broker gate is installed. Add the tool to the file named by `LACONIQ_MCP_BROKER_CONTEXT`, or unset that variable and start again. LaconIQ Corridor starts without a broker file. |
| `UNSUPPORTED_OPERATION` | CLI exit `2`. Read the reason. For `desktop_approve_ticket`, a person runs `corridor approve <ticketId>`, then retries with `approval_ticket`. |
| `WINDOW_NOT_FOUND` | CLI exit `3`. Run `corridor list-windows` and pass a listed window id. |

MCP tool calls that return these strings keep the server running. The CLI exit in the table is the process status from `corridor` in a terminal.

## JSON-RPC

`corridor mcp` reads one JSON object per line. These integers are `error.code` on the response. They are not the string codes above.

| Code | Next step |
| --- | --- |
| `-32700` | The line was not JSON. Send one JSON object per line. |
| `-32600` | The object needs `"jsonrpc": "2.0"` and a `method` string. |
| `-32601` | That method is not implemented. LaconIQ Corridor answers `initialize`, `ping`, `tools/list`, and `tools/call`. |
| `-32602` | `tools/call` needs a string `name`. |
| `-32603` | The tools list or a tool payload could not be serialized. Retry. If it keeps failing, quit and start `corridor mcp` again. |
| `-32002` | Send `initialize` before other requests. `ping` is allowed before `initialize`. |

A notification has no `id`. LaconIQ Corridor does not write a response for it.

## Startup lines

These are standard-error lines, not `error_code` values. The process exits `1`.

- `[LACONIQ_BROKER_FATAL]` means `LACONIQ_MCP_BROKER_CONTEXT` is set and that file failed to load. Fix the file so this user owns it and its mode is `0600`, or unset the variable. An invalid file stops startup. LaconIQ Corridor starts without a broker file.
- `[LACONIQ_FATAL] Audit logging could not start` means this user could not write the temporary directory. Confirm that, then start again.
- `[LACONIQ_FATAL] Desktop service could not start` means ticket storage could not be prepared. Read the reason, fix it, then start again. Ticket files live in `$TMPDIR/laconiq-corridor-<uid>/approvals`.
