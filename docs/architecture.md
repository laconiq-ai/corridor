# Architecture

People read **LaconIQ Corridor**.

This page is the Mac path from `corridor mcp` to a click, type, set-value, press, or focus. That path is the MCP server, the tool registry, the approval store, and the accessibility driver.

## Launch

`corridor mcp` and `corridor --mcp` start in `Sources/laconiq-corridor/main.swift`. On macOS, and without `--mock`, that file sets the driver to `MacOSAccessibilityDriver.shared`. It builds `DesktopService` with `requireApprovalForMutations` true and `allowPhysicalKeyboard` true. `DesktopService` creates an `ApprovalStore` when the caller does not pass one. It then builds `MCPServerEngine` and calls `run()`.

The default launch has no broker file. If `LACONIQ_MCP_BROKER_CONTEXT` is set, `main.swift` loads that file. A set but invalid file exits before the server starts. If audit logging cannot start, the process exits before the server starts.

`MCPServer` in the executable target builds the same service and engine. The `mcp` command does not use that wrapper. It constructs `MCPServerEngine` itself.

`--mock` selects `MockAccessibilityDriver` for this launch. That driver is not the Mac accessibility path.

Any other command uses `CLIRunner` with the driver `main.swift` already chose. `corridor approve <ticketId>` calls `DesktopService.approveTicket`, which calls `ApprovalStore.approveTicket`. That command does not perform the desktop action.

## MCP server

`MCPServerEngine` reads newline-delimited JSON-RPC 2.0 on standard input and writes one JSON line per response on standard output. Diagnostics go to standard error.

`initialize` answers with server name `laconiq-corridor` and version `1.3.2`. `ping` answers an empty result. `tools/list` returns `ToolRegistry.allTools`. `tools/call` canonicalizes the tool name (adds a `desktop_` prefix when it is missing, and turns hyphens into underscores) and `dispatchToolExecution` calls `DesktopService`.

A call with no `id` is a notification. The engine writes no response for it. While the server is uninitialized, a request other than `initialize` or `ping` is rejected.

Click, type, set-value, press, and focus without `approval_ticket` call the matching `DesktopService` method. With approval required, that method stores a ticket and returns `approval_required`. It does not call the driver. The same call with `approval_ticket` calls `DesktopService.executeTicket`.

`desktop_approve_ticket` is rejected inside the engine. MCP tools cannot approve tickets. A person runs `corridor approve <ticketId>`, then the caller retries with `approval_ticket`.

## Tool registry

`ToolRegistry.allTools` is the list `tools/list` publishes. There are seventeen tools:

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

`desktop_approve_ticket` is not in the registry. Arguments and descriptions are in [MCP tools](tools.md).

When a tool filter is present, `tools/list` and `tools/call` keep only names the filter allows. The default Mac launch sets no filter.

## Approval store

`ApprovalStore` writes one JSON file per ticket:

`$TMPDIR/laconiq-corridor-<uid>/approvals/ticket-<ticketId>.json`

`<uid>` is the process user id. When `TMPDIR` is unset, the directory is under `/tmp`. The directory is mode `0700` and owned by that user. Each ticket file is mode `0600`. The ticket id is a UUID. Approve, reject, consume, and invalidate take an exclusive `flock` on that file.

A ticket starts `pending`. `corridor approve` moves it to `approved`. `executeTicket` consumes an `approved` ticket and moves it to `consumed`. A consumed ticket cannot be consumed again. Reject moves `pending` to `rejected`. A ticket lasts 900 seconds. `expiresAt` is `createdAt + 900`. Past `expiresAt`, approve and consume fail and the status becomes `expired`. A digest or live-target failure can move it to `invalidated`.

`executeTicket` checks the action, ref, session, and argument digest against the stored ticket before consume. After consume it checks the target digest, asks the driver to `verifyElement` (press skips that check), then calls `performClick`, `performSetValue`, `performFocus`, `performType`, or `performPress`.

Creating a ticket extends the matching session locator in `ReferenceStore` until `expiresAt`, so the ref still resolves on the retry. Press targets are synthetic locators and are not stored as element refs. The approval steps are in [Approval](approval.md).

## Accessibility driver

On this Mac the driver is `MacOSAccessibilityDriver` in `LaconiqMacOS`. It implements `PlatformAccessibilityDriver`. The executable links `LaconiqMacOS` only on macOS.

The driver reads permission with `AXIsProcessTrusted`. `promptIfNeeded` uses `AXIsProcessTrustedWithOptions`. Snapshot, click, set-value, focus, type, and press go through `AppResolver`, `AXElementReader`, `AXActionExecutor`, and `RefRegistry`. `verifyElement` checks locator expiry, process liveness, process start time and bundle id, window liveness, the element path, and role, subrole, identifier, and title hash before an action.

`DesktopService` calls that driver for status, permissions, application and window lists, snapshots, verification, and the action after a ticket is consumed. The MCP launch sets `allowPhysicalKeyboard` true on the driver. `executeTicket` refuses a destructive shortcut before `performPress`. The permission check is in [Accessibility](accessibility.md).

## Other systems

LaconIQ Corridor runs on macOS. This repository has no Windows or Linux driver.

On a build that is not macOS, `main.swift` uses `UnverifiedAccessibilityDriver` with platform name `Unknown`. Its permission check reports unverified, and list, snapshot, click, set-value, focus, type, press, and verify throw `DriverError.unverifiedPlatform`.

## Names

The display name, the package id `laconiq-corridor`, the command `corridor`, and the app id are in [Names](naming.md).
