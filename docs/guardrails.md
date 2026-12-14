# Guardrails

LaconIQ Corridor exposes the seventeen accessibility tools in [docs/tools.md](tools.md). That list has no shell tool and no tool that reads or writes a file path you choose.

Secure fields are masked before their value is read. If the role or subrole is `AXSecureTextField`, the snapshot value is `[PROTECTED_SECURE_FIELD]` and `kAXValueAttribute` is not copied. The same mask is used when the identifier, description, title, or role description contains one of these words: `password`, `passcode`, `secret`, `token`, `ssn`, `api_key`, `apikey`, `api-key`, `api key`, `pin`, `credential`, `social security`, `social_security`. Hyphens and underscores in those strings are treated as spaces.

Destructive shortcuts are refused before a press ticket is created. The error code is `DESTRUCTIVE_SHORTCUT_BLOCKED`. A shortcut is blocked when any of these is true. Extra modifiers do not make it allowed.

- The modifiers include command, and the key is `q` or `w`. Command can be written `cmd` or `command`. This blocks `cmd+q` and `cmd+w`.
- The modifiers include command and option, and the key is `esc` or `escape`. Option can be written `opt`, `option`, or `alt`. This blocks `cmd+opt+esc` and `cmd+option+escape`.
- The modifiers include control and command, and the key is `q`. Control can be written `ctrl` or `control`. This blocks `ctrl+cmd+q`.
- The modifiers include control and option, and the key is `delete` or `backspace`. This blocks `ctrl+opt+delete` and `ctrl+option+backspace`.

The macOS press path applies that same list again before it posts a key event.

On the MCP launch, physical typing and key press are enabled, and the destructive list stays blocked. A terminal `corridor type` or `corridor press` leaves physical keyboard injection off unless `LACONIQ_ALLOW_KEYBOARD=1` or the flag `--enable-keyboard`, `--allow-physical-keyboard`, or `-k` is set. The destructive list stays blocked in that case too.

`desktop_press` and `corridor press` require a target app. The combo is sent only after that app is frontmost. An optional window title must match the focused window.
