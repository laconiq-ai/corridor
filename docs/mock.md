# --mock

People read **LaconIQ Corridor**.

`--mock` runs this launch on `MockAccessibilityDriver`, an in-memory accessibility driver. It does not drive the GUI.

## Which driver starts

`Sources/laconiq-corridor/main.swift` looks for an argument equal to `--mock`. When that argument is present, the process constructs `MockAccessibilityDriver()` and uses it for the whole launch. `mcp` and `--mcp` pass that driver to `DesktopService` and then to `MCPServerEngine`. Every other command passes it to `CLIRunner`.

A macOS launch without the flag uses `MacOSAccessibilityDriver.shared`.

`CLIRunner` also recognizes `--mock`. The executable has already injected `MockAccessibilityDriver`, so the runner keeps that object. It does not call `resolveMockDriver()`. On a CLI command it writes this line to standard error:

```text
[INFO] Running with MockAccessibilityDriver (--mock engaged).
```

`resolveMockDriver()` applies only when `CLIRunner` was built with no driver. That function returns `UnverifiedAccessibilityDriver(platformName: "mock")`. The `laconiq-corridor` executable always injects the driver from `main.swift`, so the running binary returns the in-memory fixture data below.

`--mock` with no command prints help and exits 2. Help describes the flag as "Run against the in-memory mock driver".

## It does not drive the GUI

`MockAccessibilityDriver` keeps three applications in a private array. Permission, application list, window list, and snapshot reads come from that array. Click, set-value, focus, type, and press update those in-memory nodes and append a `RecordedAction`. The file imports `Foundation` and `LaconiqCore` only. It does not call the Mac accessibility APIs, move the pointer, or send keystrokes. A confirmed result leaves every on-screen app unchanged.

Approval stays required. Both launch sites set `requireApprovalForMutations` to true. Click, set-value, focus, and type without a ticket return `approval_required` and skip the driver action. `press` does the same once typing is on. After a person approves the ticket, the retry still reads and writes only the in-memory tree.

## What a fresh process returns

The default permission is granted. `checkPermissions` returns platform `mock` and does not read the Mac trust setting.

A successful CLI command prints one JSON object on standard output, pretty-printed with sorted keys:

```json
{ "ok": true, "command": "<name>", "data": {} }
```

`status`, `doctor`, and `permissions` use the property names below. A snapshot uses the coding keys on `SnapshotResult` and `UIElementNode`: `snapshot_id`, `app`, `element_count`, `ref_id`, `description`, `is_enabled`, and `is_focused`.

### status

`corridor --mock status` exits 0.

| field | value |
| --- | --- |
| `accessibility` | `granted` |
| `platform` | `mock` |
| `osVersion` | `1.0` |
| `architecture` | `arm64` |
| `isTrusted` | `true` |

Standard error also reports the accessibility permission as granted.

### doctor

`corridor --mock doctor` exits 0. `binaryPath` is the resolved path of this executable. `accessibility` is `granted` and `isTrusted` is `true`. Those fields report the mock permission.

### permissions

`corridor --mock permissions` exits 0.

| field | value |
| --- | --- |
| `accessibility` | `granted` |
| `isGranted` | `true` |
| `canPrompt` | `false` |
| `guidance` | `Permission granted.` |

### list-apps

`corridor --mock list-apps` exits 0. `data.apps` has three entries. Each is active and not hidden.

| pid | name | bundleId |
| --- | --- | --- |
| 1001 | MockEditor | `com.laconiq.mock.editor` |
| 1002 | MockTerminal | `com.laconiq.mock.terminal` |
| 1003 | MockSettings | `com.laconiq.mock.settings` |

### list-windows

`corridor --mock list-windows` exits 0. `data.windows` has three entries. Each is accessible.

| id | title | pid | bounds | focused |
| --- | --- | --- | --- | --- |
| `win_1` | MockEditor — Untitled.txt | 1001 | x 0, y 0, width 1024, height 768 | yes |
| `win-1002-1` | MockTerminal — zsh | 1002 | x 100, y 100, width 800, height 600 | no |
| `win-1003-1` | MockSettings — Preferences | 1003 | x 200, y 200, width 600, height 450 | no |

### snapshot

A snapshot is one window: the window passed with `--window`, or the first window of the named app. The first capture in the process uses snapshot id `s1`. The next capture uses `s2`. Element refs are `@<snapshotId>:e<n>` in depth-first order. The default depth is 12 and bounds are included.

`corridor --mock snapshot --app MockEditor` returns app `MockEditor`, pid 1001, and `element_count` 6:

1. `@s1:e1` — role `AXWindow`, title `MockEditor — Untitled.txt`
2. `@s1:e2` — role `AXToolbar`, title `Toolbar`
3. `@s1:e3` — role `AXButton`, title `Save`, action `AXPress`
4. `@s1:e4` — role `AXButton`, title `Submit`, action `AXPress`
5. `@s1:e5` — role `AXTextField`, title `Document Area`, value `Hello, LaconIQ!`
6. `@s1:e6` — role `AXTextField`, subrole `AXSecureTextField`, title `Password`, value `[PROTECTED_SECURE_FIELD]`

The password node keeps a secret in memory. The snapshot value is `[PROTECTED_SECURE_FIELD]`.

`corridor --mock snapshot --app MockTerminal` returns pid 1002 and `element_count` 3. The window root is an `AXGroup` titled `TerminalView`, then an `AXStaticText` titled `user@laconiq-mac ~ % `, then an `AXTextField` titled `Command Input` with an empty value.

`corridor --mock snapshot --app MockSettings` returns pid 1003 and `element_count` 2. The root is an `AXWindow` titled `MockSettings — Preferences`, with an `AXTextField` titled `Username` and value `admin`.

The app name matches case-insensitively: an exact name first, then a name that contains the query. An unknown name fails with `APP_NOT_FOUND`. More than one match fails as an ambiguous application name.

## What a mutation returns

Click, set-value, focus, and type without a ticket print `approval_required` and exit 5. The mock action is skipped.

`press` requires typing to be on first (`--enable-keyboard`, `--allow-physical-keyboard`, `-k`, or `LACONIQ_ALLOW_KEYBOARD=1`). Without that, `press` fails before a ticket. With typing on, `press` without a ticket also returns `approval_required`. `mcp` turns typing on for that launch. A destructive combo is refused.

After a person approves the ticket and the same command is retried with it, the driver returns outcome `confirmed` and updates memory only:

| action | memory change | message |
| --- | --- | --- |
| click | records the click | `Clicked element <ref>` |
| set-value | writes the string on the node | `Set value of element <ref>` |
| focus | marks the node focused | `Focused element <ref>` |
| type | replaces or appends the node value | `Typed text into element <ref>` |
| press | records the combo for an in-memory pid | `Pressed combo: <combo>` |

Type uses the same keyboard switch when the ticket is consumed. None of these results drives the GUI.

`corridor --mock mcp` answers every tool from this same driver. The tools return the in-memory apps, windows, and tree. They do not drive the GUI.
