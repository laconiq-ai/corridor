# Index

People read LaconIQ Corridor.

- [README.md](../README.md): LaconIQ Corridor is a free local macOS MCP server and CLI (`corridor`) with human-approved screen, file and command tools.
- [docs/accessibility.md](accessibility.md): LaconIQ Corridor checks macOS Accessibility with `AXIsProcessTrusted`. Until that check is granted, the Mac tool cannot read or drive the accessibility tree.
- [docs/approval.md](approval.md): LaconIQ Corridor lets a person approve a pending ticket via CLI, native HUD, or Ed25519 signed operator approval. MCP tools cannot approve tickets.
- [docs/changelog.md](changelog.md): Version history for `1.3.1`, `1.2.0`, `1.1.0`, and `1.0.0`.
- [docs/clients.md](clients.md): LaconIQ Corridor starts its MCP server with `laconiq-corridor mcp` for Claude Desktop, Codex, and Cursor.
- [docs/commander.md](commander.md): Opt-in `--profile commander --allow-root <dir>` guide covering the 14 jailed filesystem, PTY, screenshot, and clipboard tools.
- [docs/guardrails.md](guardrails.md): Secure fields are masked before their value is read, destructive shortcuts are refused before a press ticket is created, and self-targeting `com.laconiq.corridor` is blocked.
- [docs/install.md](install.md): Install LaconIQ Corridor `1.3.1` via universal macOS tarball or `swift build -c release` and `scripts/install.sh`.
- [docs/limits.md](limits.md): Bounds enforced by LaconIQ Corridor across default accessibility mode and `LaconiqCommander`.
- [docs/naming.md](naming.md): People read LaconIQ Corridor. Computers read `laconiq-corridor`. The command is `corridor`. The app id is `com.laconiq.corridor`.
- [docs/tools.md](tools.md): Reference for the 17 default accessibility tools and the 14 opt-in `--profile commander` tools.
- [docs/troubleshooting.md](troubleshooting.md): Exit codes and startup diagnostics for Accessibility permissions, broker context, TLS/allow-root checks, and `corridor doctor`.
- [docs/uninstall.md](uninstall.md): Remove `~/.local/bin/corridor` and `~/.local/bin/laconiq-corridor`.
