# Protocol version

People read **LaconIQ Corridor**.

`handleInitialize` in `Sources/LaconiqCore/Protocol/MCPServerEngine.swift` chooses the `protocolVersion` an `initialize` request returns. `processMessage` calls that function when the line is one JSON object, `jsonrpc` is the string `2.0`, `method` is the string `initialize`, and the object has an `id` key. The id may be a string, a number, or null, and the response echoes it.

A line with no `id` key is a notification. `handleNotification` records `Absorbed notification: initialize` on standard error and writes nothing on standard output. That path leaves `protocolVersion` unchosen.

The handler sets the server state to `initializing`, then chooses the version from this request alone. An earlier result is left unread.

## What the client sends

The only input is `params.protocolVersion`, and only when that value is a string. `processMessage` passes `params` when it is a JSON object.

The requested version is absent when `params` is missing, when `params` is not an object, when `protocolVersion` is missing, or when `protocolVersion` is a number, a boolean, null, an array, or an object. Other keys on `params` stay unread.

## Client versions it accepts

The handler accepts two client strings, by exact equality with the list `["2025-06-18", "2024-11-05"]`:

- `2025-06-18`
- `2024-11-05`

An accepted string is the returned `protocolVersion`. `2024-11-05` matches on this check. The comparison in the next section runs only for a string outside the list.

## How every other string is answered

A string outside that list is compared with Swift `>=` to `2025-06-18`. Swift orders the strings by Unicode scalar. A string that starts with `2025-06-18` and then has more characters compares greater.

| Requested `protocolVersion` | Returned `protocolVersion` |
| --- | --- |
| `2025-06-18` | `2025-06-18` |
| `2024-11-05` | `2024-11-05` |
| any other string greater than or equal to `2025-06-18` | `2025-06-18` |
| absent, or any remaining string | `2024-11-05` |

Every request that reaches `handleInitialize` returns a result whose `protocolVersion` is `2025-06-18` or `2024-11-05`.

These requested strings follow the same rules:

| Requested string | Returned `protocolVersion` |
| --- | --- |
| `2025-11-25` | `2025-06-18` |
| `2025-06-18-draft` | `2025-06-18` |
| `9` | `2025-06-18` |
| `2025-06-17` | `2024-11-05` |
| `2025-03-26` | `2024-11-05` |
| `2024-12-01` | `2024-11-05` |
| `2024-10-07` | `2024-11-05` |
| `""` | `2024-11-05` |

`2025-03-26` is a later calendar date than `2024-11-05` and an earlier calendar date than `2025-06-18`. Scalar order places it before `2025-06-18`, so the returned version is `2024-11-05`. `2024-12-01` follows that same comparison. `9` returns `2025-06-18` because the scalar `9` compares greater than the scalar `2`.

The other result fields are described in [Initialize](initialize.md). A later `initialize` request runs this choice again from its own `params`.
