# Blocked launch

LaconIQ Corridor exits `4` from `corridor status` and `corridor permissions` when Accessibility is not granted. The guidance string is:

`Accessibility permission denied. Please enable under System Settings > Privacy & Security > Accessibility.`

Turn it on under **System Settings → Privacy & Security → Accessibility** for the app that starts the binary. `corridor permissions --prompt` asks macOS to show the prompt. Details are in [Accessibility](accessibility.md).

The MCP process exits `1` and writes one of these lines to standard error when startup itself stops:

- `[LACONIQ_BROKER_FATAL]` followed by the load error. This happens when `LACONIQ_MCP_BROKER_CONTEXT` is set to a path and that file is invalid. Leave the variable unset for the free local launch. That launch uses no broker file and no account.
- `[LACONIQ_FATAL] Fail-closed: audit initialization failed:` followed by the error. The server creates its directory at `$TMPDIR/laconiq-corridor-<uid>` before it accepts MCP input. Startup stops when that directory cannot be made secure.
- `[LACONIQ_FATAL] Failed to initialize DesktopService:` followed by the error. Ticket storage is `$TMPDIR/laconiq-corridor-<uid>/approvals`. That directory must be mode `0700`, owned by the current user, and not a symbolic link.

A running MCP server that was started without `LACONIQ_MCP_BROKER_CONTEXT` does not apply the kill-switch file. The variable above is the broker path that turns the allowlist gate on.
