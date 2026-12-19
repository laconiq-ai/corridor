<p align="center">
  <img src="assets/corridor-macos-icon-1024.png" alt="LaconIQ Corridor app icon" width="128">
</p>

<h1 align="center">LaconIQ Corridor</h1>

<p align="center">
  Let your AI apps use your Mac. You approve every action.
</p>

<p align="center">
  <a href="https://corridor.laconiq.ai/releases/LaconIQ-Corridor-1.3.2.dmg"><b>Download for Mac</b></a>
  &nbsp;|&nbsp;
  <a href="https://corridor.laconiq.ai"><b>Portal (corridor.laconiq.ai)</b></a>
  &nbsp;|&nbsp;
  <a href="docs/install.md">Install guide</a>
</p>

<p align="center">
  <sub>Version 1.3.2 &nbsp;|&nbsp; macOS 13 or later &nbsp;|&nbsp; Free, Apache 2.0</sub>
</p>

LaconIQ Corridor is a free, open-source (Apache 2.0) local MCP server and command-line tool for macOS. It lets AI apps such as Claude, Cursor, Codex, Gemini CLI, and Antigravity see your screen, read and write files in folders you allow, and run commands. The Mac app and MCP server run locally on your Mac, need no account, and send nothing to LaconIQ. The hosted portal at [corridor.laconiq.ai](https://corridor.laconiq.ai) is separate and optional, and is not part of this repository.

## How it works

```mermaid
flowchart LR
    subgraph Mac["Your Mac (local only, Apache 2.0)"]
        direction LR
        AI["AI App (Claude, Cursor, Codex)"] -->|"asks"| Corridor["Corridor on your Mac"]
        Corridor -->|"holds request"| Approvals{"Approvals"}
        Approvals -->|"approved"| Target["Your Mac Apps & Files"]
    end

    Portal["Portal (corridor.laconiq.ai)"]
    Portal -.->|"optional viewing and downloads"| Corridor

    style Portal stroke-dasharray: 5 5
```

The AI app asks. Corridor holds the request until you approve it. Then it acts. The optional hosted portal serves downloads and viewing only; nothing leaves your Mac in the local app.

## Quick Start

1. [Download `LaconIQ-Corridor-1.3.2.dmg`](https://corridor.laconiq.ai/releases/LaconIQ-Corridor-1.3.2.dmg) (signed and notarized by Apple), drag **LaconIQ Corridor** to **Applications**, open it, and allow Accessibility.
2. Run one command in Terminal (click **Install / Update CLI** in the app first if `corridor` is not on your `PATH`):

```sh
corridor up
```

`corridor up` sets up `~/Projects/my-app` with a 24-hour workspace grant, backs up and connects detected AI apps, and opens the local dashboard. Restart your AI app afterward.

Pass `--workspace <dir>` to use another folder. More options: [install guide](docs/install.md), [AI app setup](docs/clients.md).

<details>
<summary><b>Alternative: add from your AI app (plugins)</b></summary>

After installing the app and allowing Accessibility, these work without `corridor up`:

- **Codex:** `codex plugin marketplace add laconiq-ai/corridor`, then install LaconIQ Corridor from the plugin list.
- **Claude Code:** `/plugin marketplace add laconiq-ai/corridor`, then `/plugin install laconiq-corridor@laconiq`
- **Gemini CLI:** `gemini extensions install https://github.com/laconiq-ai/corridor`

</details>

<!-- DEMO: assets/demo.gif goes here -->

## What it can do

| Tool group | What it does |
|---|---|
| `desktop_*` | See apps and windows. Click, type, press keys, set values, take a screenshot, use the clipboard. |
| `fs_*` | List, read, search, edit and write files inside folders you allow. |
| `proc_*` | Start, watch, send input to and stop commands in a managed terminal. |

The `desktop_*` tools are on by default. The `fs_*` and `proc_*` tools need `--profile commander`. See [MCP tools](docs/tools.md).

## Safety model

- **Approval tickets.** Every change waits for you. Approve with `corridor approve <ticketId>` or in the on-screen panel. AI apps cannot approve for themselves.
- **Session approvals.** Approve once per AI session and app, not every click. It ends after 30 idle minutes, 8 hours or a restart. Run `corridor approvals stop` to end it now. Use `corridor approvals mode per-action` to be asked every time.
- **Destructive shortcuts are blocked.** Quit, delete and similar key combinations never run.
- **Sign-in folders are protected.** Commands cannot read or change `.ssh`, `.aws`, `.gnupg`, Keychains, `.config/gh`, `.netrc`, `.docker`, AI agent config folders, shell history, browser profiles, Messages or Mail.
- **Folder rules expire.** `corridor permissions` sets rules from 60 seconds to 7 days.
- **Activity log.** Every action is written to a local log that shows tampering.

Read more in [guardrails](docs/guardrails.md) and [approval](docs/approval.md). To report a problem, see [SECURITY.md](SECURITY.md).

## Build from source

**Prerequisite:** Xcode or Xcode Command Line Tools (`xcode-select --install`).

```sh
swift build -c release
scripts/install.sh
scripts/test.sh
```

`scripts/install.sh` puts `laconiq-corridor` and the `corridor` link in `~/.local/bin`. See [CONTRIBUTING.md](CONTRIBUTING.md).

## Verify your download

```sh
shasum -a 256 LaconIQ-Corridor-1.3.2.dmg
shasum -a 256 LaconIQ-Corridor-1.3.2-macos-universal.app.zip
shasum -a 256 laconiq-corridor-1.3.2-macos-universal.tar.gz
```

| File | sha256 |
|---|---|
| [`LaconIQ-Corridor-1.3.2.dmg`](https://corridor.laconiq.ai/releases/LaconIQ-Corridor-1.3.2.dmg) | `f7b6fb03bfe22240350b3f2309e34e5441b49d75bc6d0b59cd42c03d0e78388d` |
| [`LaconIQ-Corridor-1.3.2-macos-universal.app.zip`](https://corridor.laconiq.ai/releases/LaconIQ-Corridor-1.3.2-macos-universal.app.zip) | `2e076f0d8a14996a763473f934ab493103dbe66db984169c9c630d7222ddcb33` |
| [`laconiq-corridor-1.3.2-macos-universal.tar.gz`](https://corridor.laconiq.ai/releases/laconiq-corridor-1.3.2-macos-universal.tar.gz) | `b2ee1a64a879705ce8945bf23e3096155a927a057c4086c69a7ac1c19148cd7c` |

All three are signed with a Developer ID certificate (LACONIQ LLC, Team ID X93V4P7UJ5) and notarized by Apple.

## More docs

[Install](docs/install.md) | [AI app setup](docs/clients.md) | [Tools](docs/tools.md) | [Files and commands](docs/commander.md) | [Troubleshooting](docs/troubleshooting.md) | [Uninstall](docs/uninstall.md) | [Limits](docs/limits.md) | [Changelog](CHANGELOG.md)

## Contributing & Community

Contributions are welcome! Whether you are fixing a bug, sharpening docs, improving an AI client plugin (Claude Code, Codex, Cursor, Gemini CLI), or sending a small pull request, we are glad to have your help.

- **Contribute:** Read [CONTRIBUTING.md](CONTRIBUTING.md) for local build/test steps and PR guidelines (Apache License 2.0, no sign-off or DCO required).
- **Bugs & ideas:** Open an issue on [GitHub Issues](https://github.com/laconiq-ai/corridor/issues) using the bug report or feature request template.
- **Community standards:** Follow our [Code of Conduct](CODE_OF_CONDUCT.md).
- **Security issues:** Please do not open a public issue. See [SECURITY.md](SECURITY.md) to report privately.

## License

Apache License 2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE). Questions: support@laconiq.ai. Site: https://corridor.laconiq.ai.

Corridor Remote, a separate hosted service for using Corridor from web AI apps, is not part of this repository.
