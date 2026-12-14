# Destructive shortcuts

LaconIQ Corridor blocks these keyboard shortcuts on press. The keys are not sent. Approving a ticket leaves the block in place. Enabling typing leaves the block in place.

A shortcut matches when every modifier named in a rule is held. Extra modifiers stay blocked. The key is compared in lowercase. `esc` and `escape` are the same key. `delete` and `backspace` are the same key.

## Blocked

- Command and `q`
- Command and `w`
- Command, Option, and `esc` or `escape`
- Control, Command, and `q`. Command and `q` already includes this combo.
- Control, Option, and `delete` or `backspace`

The Mac press path checks this same list again. That check blocks no further shortcut.

## Names you can type

- Command: `cmd`, `command`, `super`, `win`, `meta`
- Option: `opt`, `option`, `alt`
- Control: `ctrl`, `control`
- Shift: `shift`
- Function: `fn`, `function`

Join the parts with `+`. Order does not matter. These strings are blocked:

- `cmd+q`
- `command+q`
- `shift+cmd+q`
- `ctrl+cmd+q`
- `cmd+w`
- `meta+w`
- `cmd+opt+esc`
- `command+option+escape`
- `ctrl+opt+delete`
- `control+alt+backspace`

## Error

The code is `DESTRUCTIVE_SHORTCUT_BLOCKED`.

`corridor press`, the service, and the driver report: Shortcut '<combo>' stays blocked. Next: choose a shortcut that does not quit, close, or force-quit, then retry.

The Mac action bridge reports: Destructive shortcut blocked by security policy: '<combo>'.

That next step names quit, close, and force-quit. The blocked list above is the whole check, including Control and Command with `q`, and Control and Option with `delete` or `backspace`.
