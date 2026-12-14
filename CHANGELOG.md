# Changelog

All notable changes to LaconIQ Corridor are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/).

## 1.3.2 (2026-12-14)

- The Mac app shows the new LaconIQ Corridor icon.
- MCP `serverInfo.icons` now link to https://corridor.laconiq.ai/brand/, where the icons are served (the old links returned 404).
- `corridor version` and the MCP `serverInfo` version are `1.3.2`.

## 1.3.1 (2026-12-13)

Local only. The Swift code and tests for this release are in this repository.

### Added

- Per-session approvals: approve once per AI session per app instead of every click. Check or end them with `corridor approvals` (`status`, `stop`). `corridor approvals mode per-action` keeps the strict ask-every-time behaviour.
- Commands can run for up to 8 hours (the limit was 30 minutes).
- `proc_status` can wait up to 10 seconds for new output.
- Homebrew and `~/.local/bin` tools run by name.

### Changed

- `ps` runs with a keyword allowlist and never prints command arguments or environment variables.
- Corridor state moves to the per-user temp folder when `TMPDIR` is missing or points at the shared `/tmp`.

### Security

- Commands cannot read or change sign-in and private folders: `.ssh`, `.aws`, `.gnupg`, Keychains, `.config/gh`, `.netrc`, `.docker`, AI agent config folders, shell history, browser profiles, Messages and Mail. Tools that need those sign-ins must be run in your own terminal.
- Known limit: when the command sandbox is off (`--no-sandbox-proc`) or cannot start, commands run with your full user rights and these blocks do not apply.

### Distribution

- The `.dmg`, `.app.zip` and `.tar.gz` are signed with a Developer ID certificate (LACONIQ LLC, Team ID X93V4P7UJ5) and notarized by Apple.
- Added `SECURITY.md`, `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, issue and pull request templates, and listing manifests (`gemini-extension.json`, `glama.json`, `.cursor-plugin/plugin.json`, `.mcp.json`).

## 1.3.0 (open-source local edition)

- First public source release of the local Mac server under the Apache License 2.0.
- 17 screen and app tools with single-use approval tickets, and 14 opt-in file, command, screenshot and clipboard tools under `--profile commander`.
- Time-limited folder rules (`corridor permissions`), setup notes (`corridor memory`) and a tamper-evident local activity log.
- `corridor up` connects Claude Desktop, Claude Code, Codex, Cursor, Gemini CLI and Antigravity in one step, with backups.
- Corridor Remote, a separate hosted service for using Corridor from web AI apps, is not part of this repository.
