# Press combo split

People read **LaconIQ Corridor**.

LaconIQ Corridor splits a press combo string in `KeyCombo.parse` (`Sources/LaconiqCore/Driver/DriverTypes.swift`). `corridor press` passes the combo argument to `KeyCombo.parse`. `DesktopService.press` and `DesktopService.executeTicket` pass the combo through `parseKeyComboSafe`, which calls `KeyCombo.parse`. The split stores `modifiers`, `key`, and `rawString`.

## Outer trim

`parse` removes leading and trailing whitespace and newlines. That trimmed string is `rawString`. A string that is empty after the trim throws `Key combo cannot be empty.`

## Plus as the key

When the trimmed string ends in `+`, `parse` drops that character and trims whitespace. When the remainder also ends in `+`, the key is `+`. `parse` drops that second `+`, trims whitespace, and reads the remainder as the modifier list.

The modifier list is split on `+`. Empty segments stay in the list. Each segment is trimmed of leading and trailing whitespace, and each segment has to be a modifier name from the table below.

`cmd++` stores command and the key `+`. `ctrl+shift++` stores control, shift, and the key `+`. `cmd + +` stores command and the key `+`. `  cmd++  ` stores `rawString` `cmd++`, command, and the key `+`.

The plus-key path throws in these cases:

- The modifier list is empty or still ends in `+`. The reason is `Malformed key combo: repeated '+' delimiter or missing modifier.` `++`, `+++`, and `cmd+++` throw this.
- The modifier list starts with `+`. The reason is `Malformed key combo: leading '+' delimiter.` `+cmd++` throws this.
- A segment is empty after the whitespace trim. The reason is `Malformed key combo: empty token or repeated '+' delimiter.`
- A segment is outside the modifier table. The reason is `Invalid modifier in combo: '<name>'`. `a++`, `foo++`, and `cmd+foo++` throw this. The name in the reason is the segment after the whitespace trim.

A trimmed string that ends in a single `+` throws `Malformed key combo: trailing '+' delimiter.` `+`, `cmd+`, and `cmd+shift+` throw this.

## Split on `+`

A trimmed string that starts with `+` throws `Malformed key combo: leading '+' delimiter.` `+c` and `+cmd+a` throw this.

Any other string is split on `+`. Empty segments stay in the list. A segment that is empty after trimming whitespace throws `Malformed key combo: empty token or repeated '+' delimiter.` `cmd++c`, `cmd+ +c`, and `cmd++shift` throw this.

Each remaining segment is trimmed of leading and trailing whitespace. `KeyModifier.parse` lowercases the segment and trims whitespace. A name in this table sets that modifier. A repeated name leaves the set as it is. `cmd+command+c` stores command and the key `c`. `opt+alt+a` stores option and the key `a`.

- Command: `cmd`, `command`, `super`, `win`, `meta`
- Shift: `shift`
- Option: `opt`, `option`, `alt`
- Control: `ctrl`, `control`
- Function: `fn`, `function`

## Which segment is the key

`parse` walks the segments from left to right. A segment in the table joins `modifiers`. The segment outside the table is the key, stored lowercased. A second segment outside the table throws `Multiple target keys specified in combo: '<first>' and '<second>'`. The first name in that reason is lowercased. The second name keeps the case left after the whitespace trim. `cmd+A+B` reports `'a'` and `'B'`. `a+cmd+b` reports `'a'` and `'b'`.

The key can stand before, between, or after modifier names. `c+cmd`, `cmd+c`, and `cmd+c+shift` each store command and the key `c`. `CMD + C` stores command and the key `c`, and `rawString` is `CMD + C`. `cmd + shift + a` stores command, shift, and the key `a`.

When every segment is in the table, `parse` throws `No target key specified in combo '<original>'`. The quoted text is the argument passed to `parse`, including leading or trailing whitespace that the outer trim removed from `rawString`. `shift`, `command`, `fn`, and `cmd+shift` throw this. `  cmd+shift  ` quotes that same text, spaces included. `return`, `tab`, and `F1` are keys with an empty modifier set. `F1` is stored as `f1`. `rawString` for `F1` is `F1`.

`KeyCombo.init` lowercases the key and trims whitespace on it again. The plus key stays `+`. Characters inside a segment stay in the key. `cmd+page up` stores the key `page up`.

A newline at either end of the whole string goes away with the outer trim. A newline inside a segment stays in that segment, because the segment trim removes whitespace and leaves newlines. For `cmd+`, a newline, and `a`, the key is a newline followed by `a`.

A split that leaves no segments throws `Invalid format.`

## Failed split

`parse` throws `DriverError.invalidKeyCombo`. `corridor press`, `DesktopService.press`, and `DesktopService.executeTicket` map that error with `ServiceError.from`. The code is `INVALID_KEY_COMBO`. The process exits `2`.

The message is `INVALID_KEY_COMBO: Key combination '<combo>' is invalid: <reason> Next: use a combo such as cmd+c, return, or tab.`

`<combo>` is the original argument. `<reason>` is the sentence from the split above.

See [Key press](press.md), [Key events](key-events.md), and [Destructive shortcuts](shortcuts.md).
