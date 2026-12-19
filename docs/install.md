# Install

LaconIQ Corridor (`1.3.2`) runs on macOS 13 (Ventura) or later (Apple silicon and Intel) with zero third-party Swift packages. Start everything in one command with `corridor up` (zero manual config editing), install with the signed and notarized disk image (`LaconIQ-Corridor-1.3.2.dmg`, recommended), use the `.app.zip` copy of the same app, extract the `.tar.gz` release archive, or build from source.

## Quickest Start: One-Command Novice Setup (`corridor up`)

After installing the CLI or app, run a single command in Terminal:

```sh
corridor up
```

`corridor up` creates or validates `~/Projects/my-app`, seals a 24-hour workspace permission grant, backs up and connects detected desktop AI apps (Claude, Cursor, OpenAI Codex, Gemini CLI, and Antigravity), and launches your local Unified Permissions Dashboard.

## Option 1: macOS Universal App Bundle (`.dmg` or `.app.zip`)

Download `LaconIQ-Corridor-1.3.2.dmg` (recommended) or `LaconIQ-Corridor-1.3.2-macos-universal.app.zip` from https://corridor.laconiq.ai. The three sha256 values are listed in [Verify your download](#verify-your-download):

1. Verify the SHA-256 checksum (optional):
   ```sh
   shasum -a 256 LaconIQ-Corridor-1.3.2.dmg
   ```
2. Open `LaconIQ-Corridor-1.3.2.dmg` (or extract `LaconIQ-Corridor-1.3.2-macos-universal.app.zip`) and move **LaconIQ Corridor.app** into **Applications**.
3. Open **LaconIQ Corridor.app** (`com.laconiq.corridor`, universal `arm64 + x86_64`) and use the 1-click setup buttons to:
   - **Install / Update CLI (`v1.3.2`):** Installs `~/.local/bin/laconiq-corridor` and symlinks `~/.local/bin/corridor`, adding `~/.local/bin` to `~/.zprofile` `PATH` if needed.
   - **Open / Check Accessibility Permission:** Opens **System Settings → Privacy & Security → Accessibility** and shows live trust status.
   - **Configure AI Clients:** Automatically registers `laconiq-corridor` in **Claude Desktop** (`~/Library/Application Support/Claude/claude_desktop_config.json`), **Cursor** (`~/.cursor/mcp.json`), **OpenAI Codex** (`~/.codex/config.toml`), and **Gemini CLI** (`~/.gemini/settings.json`).

## Option 2: Universal macOS Release Archive (`.tar.gz`)

Download `laconiq-corridor-1.3.2-macos-universal.tar.gz`, verify the SHA-256 checksum, and copy the binaries into `~/.local/bin`:

```sh
shasum -a 256 laconiq-corridor-1.3.2-macos-universal.tar.gz
tar -xzf laconiq-corridor-1.3.2-macos-universal.tar.gz
mkdir -p "$HOME/.local/bin" "$HOME/.local/share"
install -m 755 laconiq-corridor-1.3.2-macos-universal/bin/laconiq-corridor "$HOME/.local/bin/laconiq-corridor"
ln -sfn laconiq-corridor "$HOME/.local/bin/corridor"
rm -rf "$HOME/.local/share/corridor-web"
cp -R laconiq-corridor-1.3.2-macos-universal/share/corridor-web "$HOME/.local/share/corridor-web"
```

The `rm -rf` line removes only the old dashboard folder, so an upgrade replaces it instead of nesting a second copy inside it.

Next, put `~/.local/bin` first on your `PATH` (zsh, the macOS default shell), then start a fresh login shell or open a new Terminal window:

```sh
echo 'export PATH="$HOME/.local/bin:$PATH"' >> "$HOME/.zprofile"
exec zsh -l
```

Check that `corridor` is the new copy:

```sh
command -v corridor
corridor --version
```

`command -v corridor` should print your home folder followed by `/.local/bin/corridor`, and `corridor --version` should show `"version" : "1.3.2"`. If either shows something else, an older copy comes first on your `PATH`. Run `which -a corridor` to list every copy, then remove the older one or make sure the `export` line above is the last `PATH` change in `~/.zprofile`. Run `hash -r` after removing it.

To download from Terminal instead of a browser:

```sh
curl -LO https://corridor.laconiq.ai/releases/laconiq-corridor-1.3.2-macos-universal.tar.gz
```

Then run the commands above. `corridor up` finds the Local Permissions Dashboard in `~/.local/share/corridor-web`, next to `~/.local/bin`.

## macOS Gatekeeper

The 1.3.2 packages are signed with a Developer ID certificate (LACONIQ LLC, Team ID X93V4P7UJ5) and notarized by Apple, so macOS opens them without an override. If macOS still warns, check the download against the sha256 values below before you open it.

## Python for the dashboard

`corridor up` starts the Local Permissions Dashboard with `/usr/bin/python3`. On a fresh Mac, the first run may ask you to install the Command Line Tools; accept, then run `corridor up` again. `corridor up --no-dashboard` skips the dashboard and does not need Python.

## Option 3: Build from Source

**Prerequisite:** Xcode or Xcode Command Line Tools (`xcode-select --install`).

`Package.swift` targets macOS 13, names one executable (`laconiq-corridor`), and lists no third-party dependencies.

```sh
swift build -c release
scripts/install.sh
```

`scripts/install.sh` creates `~/.local/bin` if missing, installs `.build/release/laconiq-corridor` to `~/.local/bin/laconiq-corridor` with mode `0755`, and symlinks `~/.local/bin/corridor` to `laconiq-corridor`.

## Verify Installation

Put `~/.local/bin` first on `PATH` (see the commands under Option 2). MCP client configs invoke `laconiq-corridor` (or `~/.local/bin/laconiq-corridor`), while operators in a terminal invoke `corridor`.

`corridor version` prints version `1.3.2` (`laconiq-corridor 1.3.2`), the display name (`LaconIQ Corridor`), the package id (`laconiq-corridor`), the command (`corridor`), the app id (`com.laconiq.corridor`), and the page (`https://corridor.laconiq.ai`).

## Verify your download

```sh
shasum -a 256 LaconIQ-Corridor-1.3.2.dmg
shasum -a 256 LaconIQ-Corridor-1.3.2-macos-universal.app.zip
shasum -a 256 laconiq-corridor-1.3.2-macos-universal.tar.gz
```

| File | sha256 |
|---|---|
| `LaconIQ-Corridor-1.3.2.dmg` | `f7b6fb03bfe22240350b3f2309e34e5441b49d75bc6d0b59cd42c03d0e78388d` |
| `LaconIQ-Corridor-1.3.2-macos-universal.app.zip` | `2e076f0d8a14996a763473f934ab493103dbe66db984169c9c630d7222ddcb33` |
| `laconiq-corridor-1.3.2-macos-universal.tar.gz` | `b2ee1a64a879705ce8945bf23e3096155a927a057c4086c69a7ac1c19148cd7c` |
