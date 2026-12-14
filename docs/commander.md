# Jailed filesystem, PTY, screenshot, and clipboard profile (`LaconiqCommander`)

LaconIQ Corridor keeps `--profile accessibility` (17 UI tools only) as its default capability profile. Passing `--profile commander --allow-root <dir>` enables the 14 `LaconiqCommander` tools behind directory jails, secret-file and command denylists, environment scrubbing, and single-use approval tickets.

## Startup requirements and kill-switch

- **Mandatory `--allow-root` jail:** `--profile commander` requires at least one existing, non-symlink workspace directory via `--allow-root <dir>` (repeatable). System directories (`/`, `/System`, `/Library`, `/etc`, `/var`, `/tmp`), `$TMPDIR` root, and unscoped `$HOME` fail closed at startup with `ERR_INVALID_ALLOW_ROOT` (exit code `78`).
- **Optional tool narrowing and scoped writes:** `--allow-tools <comma-separated-names>` restricts which `LaconiqCommander` tools are exposed, and `--auto-approve-scoped-writes` skips interactive tickets on `fs_write` and `fs_edit` while still enforcing `PathJail` and `SecretFileDenylist`.
- **Emergency stop flag:** Exporting `CORRIDOR_DISABLE_COMMANDER=1` disables all 14 `LaconiqCommander` tools immediately (`ERR_PROFILE_TOOL_DISABLED`, exit code `69`).

## The 14 `LaconiqCommander` MCP tools

| Tool | Category | Approval Ticket Policy | Bounds & Security Guards |
| --- | --- | --- | --- |
| `fs_read` | Filesystem | None (jailed + denylist) | `<= 2 MiB` per call; UTF-8 or Base64; returns SHA-256 digest. |
| `fs_stat` | Filesystem | None (jailed + denylist) | Checks `SecretFileDenylist` before inspecting metadata. |
| `fs_list` | Filesystem | None (jailed + denylist) | `<= 2,000` entries; hides secret filenames and skips symlinks. |
| `fs_search` | Filesystem | None (jailed + denylist) | `<= 10,000` files visited, `<= 5s` wall time; skips binary and secret files. |
| `fs_write` | Filesystem | Ticket required (unless `--auto-approve-scoped-writes`) | `<= 4 MiB`; `0600` `.corridor-tmp-*` + `fsync` + atomic `rename`. |
| `fs_edit` | Filesystem | Ticket required (unless `--auto-approve-scoped-writes`) | `flock(LOCK_EX)` + `expected_sha256` verification (`ERR_FS_SHA256_MISMATCH` on drift). |
| `proc_start` | Process / PTY | Ticket required (always required for interpreters) | Max `8` concurrent; `EnvScrubber`; `CommandPolicyGate`; `openpty` + `posix_spawn` process group. |
| `proc_stdin` | Process / PTY | Ticket required | `<= 64 KiB` UTF-8 per write; session-scoped ownership check. |
| `proc_status` | Process / PTY | None (session-scoped) | `1 MiB` `PTYRingBuffer` with `cursor_offset` and `droppedBytes`. |
| `proc_list` | Process / PTY | None (session-scoped) | Lists managed processes owned by the active session. |
| `proc_kill` | Process / PTY | None (session-scoped) | Sends `SIGTERM` then `SIGKILL` to `-pgid`. |
| `desktop_screenshot` | Screen | Window: None; Display: Ticket required | `ScreenCaptureKit`; `<= 1920px` max edge, `<= 4 MiB` PNG (`byte_count` & `sha256` describe decoded PNG bytes before Base64 transport); blocks Keychain, 1Password, LaconIQ Corridor, and Secure Event Input (`ERR_SCREENSHOT_SENSITIVE_WINDOW`). |
| `desktop_clipboard_read` | Clipboard | Ticket required | `<= 64 KiB` UTF-8; blocks `ConcealedType`, `TransientType`, and 1Password pasteboard markers (`ERR_CLIPBOARD_CONCEALED_DATA`). |
| `desktop_clipboard_write` | Clipboard | Ticket required | `<= 64 KiB` UTF-8 plain text bound by SHA-256 digest. |

See [MCP tools](tools.md), and [What it does not do](limits.md) for full protocol bounds.
