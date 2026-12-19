<p align="center">
  <img src="assets/corridor-macos-icon-1024.png" alt="LaconIQ Corridor app icon" width="104">
</p>

<h1 align="center">LaconIQ Corridor</h1>

<p align="center">
  <strong>Let your AI apps use your Mac while you stay in control of every action.</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-13%2B-000000?style=flat-square&logo=apple&logoColor=white" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Arch-Apple_Silicon_%26_Intel-444444?style=flat-square" alt="Apple Silicon and Intel">
  <img src="https://img.shields.io/badge/Version-1.3.2-2563EB?style=flat-square" alt="Version 1.3.2">
  <img src="https://img.shields.io/badge/License-Apache_2.0-16A34A?style=flat-square" alt="License Apache 2.0">
  <img src="https://img.shields.io/badge/Apple-Notarized-0F766E?style=flat-square" alt="Apple Notarized">
  <img src="https://img.shields.io/badge/Account-Not_Required-6B7280?style=flat-square" alt="Account Not Required">
</p>

<p align="center">
  <a href="https://corridor.laconiq.ai/releases/LaconIQ-Corridor-1.3.2.dmg"><strong>Download for Mac (v1.3.2)</strong></a>
  &nbsp;&middot;&nbsp;
  <a href="https://corridor.laconiq.ai"><strong>Portal (corridor.laconiq.ai)</strong></a>
  &nbsp;&middot;&nbsp;
  <a href="#quick-start">Quick Start</a>
  &nbsp;&middot;&nbsp;
  <a href="#how-it-works">How It Works</a>
  &nbsp;&middot;&nbsp;
  <a href="#built-in-safety">Safety</a>
  &nbsp;&middot;&nbsp;
  <a href="#what-corridor-can-do">Tools</a>
  &nbsp;&middot;&nbsp;
  <a href="#documentation">Docs</a>
  &nbsp;&middot;&nbsp;
  <a href="#contributing--community">Contribute</a>
</p>

---

> [!NOTE]
> This repository is the free, open-source (**Apache 2.0**) local Mac app, CLI, and MCP server. It runs locally on your Mac, requires no account, and sends nothing to LaconIQ. The hosted portal at [corridor.laconiq.ai](https://corridor.laconiq.ai) (downloads and an optional separate hosted remote service) is private and not part of this repository.

## Why Corridor?

| Feature | What You Get |
| :--- | :--- |
| **Local & Private** | Runs entirely on your Mac with zero account required and zero telemetry. |
| **Human Approval First** | Every action waits for your approval; AI apps cannot approve for themselves. |
| **Works Across AI Apps** | Connects with Claude, Cursor, Codex, Gemini CLI, and Antigravity over MCP. |
| **Open & Auditable** | Apache 2.0 local source code plus a tamper-evident local activity log. |

## Quick Start

1. **Install the Mac app:** Download [`LaconIQ-Corridor-1.3.2.dmg`](https://corridor.laconiq.ai/releases/LaconIQ-Corridor-1.3.2.dmg) (Apple signed and notarized), drag **LaconIQ Corridor** to **Applications**, open it, and allow **Accessibility**.
2. **Connect your AI apps in one command:** (If `corridor` is not on your `PATH`, click **Install / Update CLI** inside the app first.)

```sh
corridor up
```

> [!TIP]
> `corridor up` sets up `~/Projects/my-app` with a 24-hour workspace grant, backs up and connects detected AI apps, and opens the local dashboard. Restart your AI app afterward. Pass `--workspace <dir>` to use a different folder. See the [install guide](docs/install.md) and [AI app setup](docs/clients.md) for more options.

<details>
<summary><strong>Alternative: install from your AI app (Codex, Claude Code, Gemini CLI plugins)</strong></summary>

After installing the Mac app and allowing Accessibility, these commands work without `corridor up`:

- **Codex:** `codex plugin marketplace add laconiq-ai/corridor`, then install **LaconIQ Corridor** from the plugin list.
- **Claude Code:** `/plugin marketplace add laconiq-ai/corridor`, then `/plugin install laconiq-corridor@laconiq`.
- **Gemini CLI:** `gemini extensions install https://github.com/laconiq-ai/corridor`

</details>

<!-- DEMO: assets/demo.gif goes here -->

## How It Works

```mermaid
flowchart LR
    subgraph Mac["Your Mac (local only, Apache 2.0)"]
        direction LR
        AI["AI App (Claude, Cursor, Codex)"] -->|"1. requests action"| Corridor["Corridor on your Mac"]
        Corridor -->|"2. holds ticket"| Approvals{"You Approve"}
        Approvals -->|"3. executes safely"| Target["Your Mac Apps & Files"]
    end

    Portal["Portal (corridor.laconiq.ai)"]
    Portal -.->|"optional downloads & separate hosted service"| Corridor

    style Portal stroke-dasharray: 5 5
```

Your AI app sends a request, Corridor holds it until you approve, and only then does it run locally on your Mac.

## What Corridor Can Do

| Tool Group | What It Does | Profile |
| :--- | :--- | :--- |
| `desktop_*` | Inspect apps and windows; click, type, press keys, set values, take screenshots, and use the clipboard. | Default |
| `fs_*` | List, read, search, edit, and write files inside folders you explicitly allow. | `--profile commander` |
| `proc_*` | Start, watch, send input to, and stop commands in a managed terminal. | `--profile commander` |

See the full [MCP Tools Reference](docs/tools.md) and [Files & Commands](docs/commander.md).

## Built-In Safety

| Guardrail | Protection |
| :--- | :--- |
| **Approval tickets** | Every change waits for you (`corridor approve <ticketId>` or the on-screen panel). AI apps cannot approve for themselves. |
| **Session approvals** | Approve once per AI session and app instead of every click. Grants end after 30 idle minutes, 8 hours, or a restart. Run `corridor approvals stop` anytime, or switch with `corridor approvals mode per-action`. |
| **Blocked destructive shortcuts** | Quit, delete, and similar dangerous key combinations never run. |
| **Protected sensitive paths** | Commands cannot read or modify `.ssh`, `.aws`, `.gnupg`, Keychains, `.config/gh`, `.netrc`, `.docker`, AI agent config folders, shell history, browser profiles, Messages, or Mail. |
| **Expiring folder grants** | `corridor permissions` scopes folder access from 60 seconds up to 7 days. |
| **Tamper-evident activity log** | Every action is recorded locally in a hash-chained log that exposes tampering. |

Read more in [Guardrails](docs/guardrails.md) and [Approvals](docs/approval.md). To report a vulnerability, see [SECURITY.md](SECURITY.md).

## Source & Verification

<details>
<summary><strong>Build from Source</strong></summary>

**Prerequisite:** Xcode or Xcode Command Line Tools (`xcode-select --install`).

```sh
swift build -c release
scripts/install.sh
scripts/test.sh
```

`scripts/install.sh` installs `laconiq-corridor` and the `corridor` symlink into `~/.local/bin`. See [CONTRIBUTING.md](CONTRIBUTING.md) for development guidelines.

</details>

<details>
<summary><strong>Verify Your Download (v1.3.2 SHA-256 Checksums)</strong></summary>

```sh
shasum -a 256 LaconIQ-Corridor-1.3.2.dmg
shasum -a 256 LaconIQ-Corridor-1.3.2-macos-universal.app.zip
shasum -a 256 laconiq-corridor-1.3.2-macos-universal.tar.gz
```

| File | SHA-256 |
| :--- | :--- |
| [`LaconIQ-Corridor-1.3.2.dmg`](https://corridor.laconiq.ai/releases/LaconIQ-Corridor-1.3.2.dmg) | `f7b6fb03bfe22240350b3f2309e34e5441b49d75bc6d0b59cd42c03d0e78388d` |
| [`LaconIQ-Corridor-1.3.2-macos-universal.app.zip`](https://corridor.laconiq.ai/releases/LaconIQ-Corridor-1.3.2-macos-universal.app.zip) | `2e076f0d8a14996a763473f934ab493103dbe66db984169c9c630d7222ddcb33` |
| [`laconiq-corridor-1.3.2-macos-universal.tar.gz`](https://corridor.laconiq.ai/releases/laconiq-corridor-1.3.2-macos-universal.tar.gz) | `b2ee1a64a879705ce8945bf23e3096155a927a057c4086c69a7ac1c19148cd7c` |

All three downloads are signed with a Developer ID certificate (LACONIQ LLC, Team ID `X93V4P7UJ5`) and notarized by Apple.

</details>

## Documentation

| Setup & Usage | Safety & Reference |
| :--- | :--- |
| [Install Guide](docs/install.md) | [Guardrails](docs/guardrails.md) |
| [AI App Setup](docs/clients.md) | [Approvals](docs/approval.md) |
| [MCP Tools](docs/tools.md) | [Architecture](docs/architecture.md) |
| [Files & Commands](docs/commander.md) | [Troubleshooting](docs/troubleshooting.md) |
| [Uninstall](docs/uninstall.md) | [Limits](docs/limits.md) |
| [Changelog](CHANGELOG.md) | [Security Policy](SECURITY.md) |

## Contributing & Community

Contributions are welcome. Whether you are fixing a bug, sharpening documentation, improving an AI client plugin (Claude Code, Codex, Cursor, Gemini CLI), or opening a focused pull request, we appreciate your help.

- **Contribute:** Read [CONTRIBUTING.md](CONTRIBUTING.md) for local build/test steps and PR guidelines (Apache License 2.0, no sign-off or DCO required).
- **Bugs & ideas:** Open an issue on [GitHub Issues](https://github.com/laconiq-ai/corridor/issues) using the bug report or feature request template.
- **Community standards:** Please follow our [Code of Conduct](CODE_OF_CONDUCT.md).
- **Security reports:** Do not open a public issue. Follow [SECURITY.md](SECURITY.md) to report privately.

## License

Licensed under the Apache License 2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE). Questions: [support@laconiq.ai](mailto:support@laconiq.ai). Site: [https://corridor.laconiq.ai](https://corridor.laconiq.ai).

Corridor Remote, a separate hosted service for using Corridor from web AI apps, is not part of this repository.
