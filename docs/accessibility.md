# Accessibility Setup (`LaconIQ Corridor.app` Trust Boundary)

LaconIQ Corridor (`1.3.2`) uses the macOS Accessibility API (`AXUIElement`) to inspect application windows and perform human-approved UI actions.

## Recommended Customer Path: Grant Accessibility Only to `LaconIQ Corridor.app`

Never grant broad macOS Accessibility control to a general-purpose terminal (`Terminal.app`, `iTerm2`, `cmux`) just to use Corridor. Instead, keep **`LaconIQ Corridor.app`** (`com.laconiq.corridor`) as your single macOS Accessibility trust boundary:

1. Move **LaconIQ Corridor.app** into `/Applications` and open it from Finder (or `open -a "LaconIQ Corridor"`).
2. Click **Open / Check Accessibility** inside the **LaconIQ Corridor 1.3.2** window.
3. In **System Settings -> Privacy & Security -> Accessibility**, toggle **LaconIQ Corridor** on.
4. Keep **LaconIQ Corridor.app** open in the background. Its built-in loopback Accessibility Broker (`127.0.0.1`, `0o600` `local-app-broker.json`) automatically serves all connected desktop AI clients (`Claude Desktop`, `Claude Code`, `Cursor`, `OpenAI Codex`, `Gemini CLI`, `Antigravity`) without granting Accessibility to any terminal or AI client app.

## Command-Line Check & Prompt

To inspect or trigger the macOS Accessibility prompt directly from the CLI:

```sh
corridor status
corridor permissions
corridor permissions --prompt
```

`corridor status` and `corridor permissions [--prompt]` exit `0` when the calling process holds Accessibility permission and `4` when it does not. Manage time-boxed folder and command rules separately with `corridor permissions list|grant|revoke|revoke-all` or in the Calm v5 Permissions Dashboard (`corridor up`).
