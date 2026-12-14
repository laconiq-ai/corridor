# What it does not do

LaconIQ Corridor is a local macOS accessibility tool with an opt-in jailed workspace profile (`LaconiqCommander`). The bounds below are what this tree implements.

- The package platform is macOS 13. The native drivers are `MacOSAccessibilityDriver` and `MacOSCommanderDriver` (`ScreenCaptureKit` + `NSPasteboard`). Windows and Linux are not supported in this repository.
- `corridor mcp` runs over standard input and output only, with no account and no broker file. This repository has no network listener and no remote transport.
- Corridor Remote, a separate hosted service for using Corridor from web AI apps, is not part of this repository.
- In the default `--profile accessibility` launch, the tool registry exposes only the seventeen accessibility tools (`ToolRegistry.allTools`). Calls to `fs_*`, `proc_*`, `desktop_screenshot`, or `desktop_clipboard_*` fail closed with `ERR_PROFILE_TOOL_DISABLED`.
- Opt-in `--profile commander` requires at least one canonical `--allow-root <dir>` jail (`ERR_INVALID_ALLOW_ROOT`), walks paths with `O_NOFOLLOW`, blocks `.env`, SSH/TLS keys, Keychain, and browser credential stores (`ERR_FS_SECRET_DENYLIST`), scrubs child environments (`EnvScrubber`), blocks `sudo`/`security`/`osascript`/`screencapture` (`ERR_PROC_COMMAND_DENYLIST`), and omits any file-deletion tool (`fs_delete` / `fs_rm`). See [Commander profile](commander.md).
- MCP tools cannot approve a ticket. A person approves in the Permissions Dashboard or with `corridor approve`. Any program with shell access on the same Mac, running as the same user, can do what that user can, including approving tickets through the dashboard, so do not give agents unsupervised shell access if approvals matter. `desktop_approve_ticket` is rejected (`UNSUPPORTED_OPERATION`) and is not in the registry. A person runs `corridor approve <ticketId>` locally, clicks the `600ms`-armed non-capturable `LaconiqMacOSHUD` prompt, or submits a detached Ed25519 operator signature over the canonical ticket preimage (`POST /mcp/approve` or `corridor approve-signed`).
- Targeting `com.laconiq.corridor` or the running LaconIQ Corridor PID is refused (`ERR_SELF_TARGET_FORBIDDEN`), screenshots of Keychain/password-manager/Secure-Input windows are refused (`ERR_SCREENSHOT_SENSITIVE_WINDOW`), and concealed clipboard items are refused (`ERR_CLIPBOARD_CONCEALED_DATA`).
- The shortcuts in [Guardrails](guardrails.md) are refused, and values of secure fields are returned as `[PROTECTED_SECURE_FIELD]`.
- A ticket lasts 15 minutes and is single-use.
