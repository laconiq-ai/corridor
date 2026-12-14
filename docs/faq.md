# FAQ

People read **LaconIQ Corridor**.

## Is local use free?

LaconIQ Corridor is a free local macOS tool. There is no monthly cap. A Spaces broker file is not required. The MCP launch starts with no broker file.

Approval tickets are JSON files on this Mac at `$TMPDIR/laconiq-corridor-<uid>/approvals/ticket-<ticketId>.json`. `<uid>` is the numeric user id of the process. When `TMPDIR` is unset, that directory is under `/tmp`.

## Is there an account?

There is no account. `corridor mcp` starts with no account and no broker file. Leave `LACONIQ_MCP_BROKER_CONTEXT` unset for that launch. The variable stays optional. If it is set and the file is invalid, startup fails closed.

## Does it run on a Mac?

LaconIQ Corridor is a free local Mac tool. It runs on macOS 13 or later. The package platform is macOS 13. The manifest has no separate Apple Silicon target and no separate Intel target. `swift build -c release` writes `.build/release/laconiq-corridor` for the Mac you build on. Install steps are in [Install](install.md).

The native driver is `MacOSAccessibilityDriver`. On any other platform the executable uses `UnverifiedAccessibilityDriver`, which reports permissions as unverified and throws `UNVERIFIED` for list, snapshot, click, type, set-value, press, and focus.

## How does a person approve an action?

On the MCP launch, click, type, set-value, press, and focus require a human approval ticket. The first call stores a ticket and returns `approval_required`. It does not perform the action.

The ticket `instructions` field says:

`A person runs 'corridor approve <ticketId>' in a terminal, then retries the same action with approval_ticket.`

1. Call the tool with the arguments you intend to run, and no ticket. A click uses a ref such as `@s1:e2`.
2. Read `ticketId` from the result. The result also includes `action`, `refId`, `targetDigest`, `expiresAt`, and `instructions`.
3. In a terminal, a person runs:

```sh
corridor approve <ticketId>
```

The command prints a JSON envelope with that ticket id and status `approved`. It does not perform the click, type, set-value, press, or focus. The default approver recorded by the command is `cli_operator`. `--by` sets another name. Approval is allowed only from `pending`, and only before `expiresAt`.

4. Retry the same tool with the same arguments plus `approval_ticket` set to that id. The server consumes the ticket and runs the action. A consumed ticket cannot be used again.

A ticket lasts 15 minutes. The store default is `900` seconds. `expiresAt` is `createdAt + 900`.

MCP tools cannot approve tickets. A person approves in the Permissions Dashboard or with `corridor approve`. Any program with shell access on the same Mac, running as the same user, can do what that user can, including approving tickets through the dashboard, so do not give agents unsupervised shell access if approvals matter. `desktop_approve_ticket` is rejected. It is not one of the seventeen tools. The error reason is: `Self-approval is forbidden: agents cannot approve their own tickets via MCP. A person runs corridor approve <ticketId>.`

`corridor reject <ticketId>` sets the ticket to `rejected`. A rejected ticket cannot be consumed.

The walkthrough for each mutating tool is in [Approval](approval.md).

## How do I allow Accessibility?

LaconIQ Corridor checks macOS Accessibility with `AXIsProcessTrusted`. Until that check is granted, the Mac tool cannot read or drive the accessibility tree.

On first run, open **System Settings → Privacy & Security → Accessibility** and allow the app that launches the binary.

```sh
corridor permissions
```

Add `--prompt` when you want macOS to show its Accessibility prompt:

```sh
corridor permissions --prompt
```

`corridor status` checks the same permission and does not prompt. When permission is missing, both commands exit `4`. The guidance string is:

`Accessibility permission denied. Please enable under System Settings > Privacy & Security > Accessibility.`

When permission is granted, the guidance string is `Accessibility permissions granted.` and the exit code is `0`.

The MCP tool `desktop_permissions` takes an optional boolean `promptIfNeeded`. It defaults to false. Set it true to trigger the system prompt. `desktop_status` reports the same permission without prompting. The same checks are in [Accessibility](accessibility.md).

## What does LaconIQ Corridor not do?

The bounds below are what this tree implements. The same list is in [What it does not do](limits.md).

- The package platform is macOS 13. The native driver is `MacOSAccessibilityDriver`. On any other platform the executable uses `UnverifiedAccessibilityDriver`, which reports permissions as unverified and throws `UNVERIFIED` for list, snapshot, click, type, set-value, press, and focus.
- The MCP launch starts with no account and no broker file.
- The tool registry has seventeen tools. None of them runs a shell. None of them takes a path to read or write your files.
- MCP tools cannot approve a ticket. `desktop_approve_ticket` is rejected, and it is not in the registry. A person runs `corridor approve <ticketId>`.
- The shortcuts in [Guardrails](guardrails.md) are refused.
- Values of secure fields and credential-named fields are returned as `[PROTECTED_SECURE_FIELD]`.
- A ticket lasts 15 minutes, then it is expired. Consuming a ticket is single-use.
- Terminal `type` and `press` stay off until `LACONIQ_ALLOW_KEYBOARD=1` or `--enable-keyboard`, `--allow-physical-keyboard`, or `-k`. The MCP launch turns typing on and still requires approval for click, type, set-value, press, and focus.
- `--mock` uses the in-memory driver and does not drive the GUI.
