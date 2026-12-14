# Startup policy fields

People read LaconIQ Corridor.

`BrokerContext.parse` reads one policy object from a broker file that has already passed the identity checks. The function is in `Sources/LaconiqCore/Governance/BrokerContext.swift`. On `laconiq-corridor mcp` and `laconiq-corridor --mcp`, `Sources/laconiq-corridor/main.swift` copies that object into `BrokerAllowlistGate` before the server reads a request. The process keeps that copy.

The key is `effectivePolicy`. When that key is absent, the key is `effective_policy`. When `effectivePolicy` is present, the reader selects it and leaves `effective_policy` unselected. The selected value may be null, a string, a number, a boolean, or an array.

The reader passes a JSON object through `JSONSerialization` and then `JSONDecoder`. A number whose fraction is zero is written as a whole number on that pass, so `0.0` and `1.0` are read as `0` and `1`.

A missing policy, or a chosen value that is not a JSON object, loads as the default policy: kill switch off, per-turn call budget 32, empty allowlist, empty tool map. The file load continues. Identity fields are checked first. Those checks are in [Broker context file](broker-file.md).

## Kill switch

The field is `kill_switch_engaged`. The reader uses `killSwitchEngaged` when the first field is absent or its value is unread.

These values are read:

- JSON `true` turns the switch on. JSON `false` leaves it off.
- Zero leaves it off. Any other number turns it on, including a negative number and a fraction. After the re-encode above, `0.0` is off and `1.0` is on.
- The strings `true` and `false`, in that spelling.

Null, an object, an array, an empty string, `TRUE`, `True`, and `1` are unread. The reader then tries the other spelling. When neither spelling is read, the switch is off.

A readable `kill_switch_engaged` is kept when `killSwitchEngaged` is also present. That includes a readable `false`.

## Per-turn call budget

The field is `per_turn_call_budget`. The reader uses `perTurnCallBudget` when the first field is absent or its value is unread. A readable snake_case value is kept, including `0`.

These values are read:

- A whole number. A value below 1 is stored as 1. A whole number from 1 through 9223372036854775807 is stored as itself. A positive whole number above 9223372036854775807 is stored as 9223372036854775807.
- A fractional number. The reader keeps the whole-number part toward zero, then stores at least 1. `7.9` is stored as 7. `0.4` and `-1.9` are stored as 1.
- A string that is an optional `+` or `-` and then digits. `9` is 9, `08` is 8, and `+8` is 8. `-2` is stored as 1. `9.0`, ` 9`, and `true` are unread.
- JSON `true` and JSON `false`. Both are stored as 1.

Null, an object, an array, or an unread string is skipped. The other spelling is tried next. When neither spelling is read, the budget is 32. The stored budget is at least 1.

How the running process counts calls against this number is in [Per-turn call budget](budget.md).

## Name list

The reader takes the first of these that is a JSON array of strings:

1. `allowlist`
2. `allowed_tools`
3. `allowedTools`

There is no `allowList` key. Every element has to be a string. One number, boolean, null, object, or array leaves that field unread, and the reader tries the next key. Strings stay as written. An empty string, surrounding spaces, and a repeated name all stay. The array order stays.

An `allowlist` array of strings is the name list, including an empty array. `allowed_tools` is the candidate when `allowlist` is absent or is not an array of strings. `allowedTools` is the candidate when both earlier fields are absent or unread.

An empty name list is replaced by the keys of a usable tool map. A non-empty name list stays as written, beside that tool map.

This empty `allowlist` therefore keeps `desktop_click` from `tools`, and leaves `allowed_tools` unused:

```json
{
  "allowlist": [],
  "allowed_tools": ["desktop_type"],
  "tools": {
    "desktop_click": {}
  }
}
```

## Tool map

The field is `tools`. The value has to be a JSON object, and every value in that object has to be a JSON object. One string, number, boolean, null, or array makes `tools` unusable as the tool map.

Each key is a tool name, kept as written. The object under the key is kept. Values inside that object may be objects, arrays, strings, numbers, booleans, or null. An empty `tools` object is an empty tool map.

When `tools` is usable, those keys and objects are the tool map. When the name list is empty, those keys are stored as the allowlist.

## Policy object as a tool map

When `tools` is absent, or is not a map of objects, the reader tries the policy object itself as a map from tool name to JSON object. That reading applies when every top-level value is a JSON object. The top-level keys are the tool names. The kill switch stays off. The budget stays 32. An empty name list then stores those keys as the allowlist.

```json
{
  "desktop_click": {},
  "desktop_type": {"enabled": true}
}
```

A `tools` object that contains a non-object value follows the same rule. If every top-level value is still an object, the top-level keys are the tool names, including the key `tools`. The keys inside `tools` stay inside that object. If any top-level value is not an object, the tool map is empty. A readable kill switch, budget, and name list in that object are still stored.

```json
{
  "kill_switch_engaged": true,
  "per_turn_call_budget": 4,
  "allowlist": ["desktop_click", "desktop_click"],
  "tools": {"desktop_type": "x"}
}
```

That object stores the switch on, the budget 4, and the allowlist `desktop_click`, `desktop_click`. The tool map is empty.

## Other keys

On the field-by-field reading, any other key is unused. The file still loads. Such a key becomes a tool name only when the whole policy object is read as a tool map.

A policy object of `{}` is the default policy.

```json
{
  "effective_policy": {
    "kill_switch_engaged": false,
    "per_turn_call_budget": 32,
    "allowlist": ["desktop_snapshot", "desktop_click"],
    "tools": {
      "desktop_focus": {"enabled": true}
    }
  }
}
```

`effectivePolicy`, `killSwitchEngaged`, `perTurnCallBudget`, `allowed_tools`, and `allowedTools` are the other spellings, on the terms above.

The stored object is the policy the gate receives at startup. The kill-switch file is in [Broker kill switch](kill-switch.md). Name matching against the stored allowlist and tool map is in [Allowlist names](allowlist.md).
