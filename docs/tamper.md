# Tampered arguments

A retry that carries an approval ticket asks LaconIQ Corridor to hash that call's argument map and compare the hash with the ticket's stored `argumentsDigest`. The code for a mismatch is `TAMPERED_ARGUMENTS_DIGEST`. How a person approves a ticket, and how a retry is sent, is in [Approval](approval.md).

## Arguments that must match

`executeTicket` hashes `expectedArguments` with `ApprovalTicket.computeArgumentsDigest` before it consumes the ticket. The `corridor` command and the MCP server pass that map when the retry includes a ticket (`--approval-ticket` / `-t`, or `approval_ticket` / `approvalTicket`).

An empty map hashes to `""`. Any other map is sorted by key. Each pair is written `key=value`, the pairs are joined with `&`, and `DigestEngine.sha256` hashes the UTF-8 bytes of that string. The result is 64 lowercase hex characters. Values are copied as stored, including a value that contains `&` or `=`.

The stored `argumentsDigest` must equal that hex string. The comparison runs when the stored digest is a non-empty string. A ticket file with no `argumentsDigest` key decodes as `""`, and that empty string leaves the comparison out.

These are the maps. Every key in the map is part of the hash.

### click

`corridor click` with `--approval-ticket`, and `desktop_click` with `approval_ticket`, pass:

- `refId`: the ref on the retry (`--ref` / `-r`, a positional ref, or MCP `ref` / `refId`)
- `headed`: the string `true` or `false`

`--headed` sets `headed` to `true`. A retry that omits the flag sends `false`. MCP reads `headed` as a boolean. A missing value, or a value that is not a boolean, becomes `false`.

### type

`corridor type` with a ticket, and `desktop_type` with `approval_ticket`, pass:

- `refId`
- `text`: the text on the retry
- `clearExisting`: the string `true` or `false`

The terminal flag `--clear` sets `clearExisting` to `true`. Omitting it sends `false`. MCP reads `clearFirst`, then `clear`, as a boolean. A missing value, or a value that is not a boolean, becomes `false`. The digest key is `clearExisting` for both the command and the tool.

### set-value

`corridor set-value` with a ticket, and `desktop_set_value` with `approval_ticket`, pass:

- `refId`
- `value`: the value on the retry (`--value` / `-v`, the remaining positional text, or MCP `value`)

### press

`corridor press` with a ticket, and `desktop_press` with `approval_ticket`, pass:

- `combo`: the shortcut string
- `app`: the app on the retry (`--app` / `-a`, or MCP `app`)
- `windowId`: the window string, or `""` when the retry omitted a window

MCP reads the window from `window`, then `windowId`. The terminal flag is `--window` / `-w`. The digest key is `windowId` when the value is empty as well.

### focus

`desktop_focus` with `approval_ticket` passes one key: `refId`.

`corridor focus` calls focus directly. That command has no approval-ticket flag and passes no `expectedArguments`, so this comparison stays out of that command.

## Outside this hash

The ticket id, the action name, the session, the caller, and the broker space sit outside `expectedArguments`. Those are compared on their own before the digest. A miss there returns `ACTION_MISMATCH`, `TARGET_MISMATCH`, `SESSION_SCOPE_MISMATCH`, `CALLER_SCOPE_MISMATCH`, or `SPACE_SCOPE_MISMATCH`. Press passes no expected ref, so the ref comparison is skipped for press. The target digest is checked after the ticket is consumed.

## What a mismatch returns

When the stored digest is non-empty and differs from the retry hash, `executeTicket` throws `ServiceError.tamperedArgumentsDigest` and returns before `consumeTicket`. The ticket status stays as it was. `invalidateTicket` is not called on this path.

The error `code` is `TAMPERED_ARGUMENTS_DIGEST`. The process exit code is `1`. `errorDescription` is:

```text
TAMPERED_ARGUMENTS_DIGEST: Ticket '<ticketId>' arguments digest does not match. Expected '<stored argumentsDigest>', computed '<digest of the retry map>'. Next: reject this ticket and run the action again to get a new one.
```

`Expected` is the digest stored on the ticket. `computed` is the digest of the retry map.

The terminal prints that description on stdout as pretty-printed JSON with sorted keys, and exits `1`. Stderr receives `[ERROR] ServiceError TAMPERED_ARGUMENTS_DIGEST`.

The stdout object has these fields:

- `ok`: `false`
- `code`: `TAMPERED_ARGUMENTS_DIGEST`
- `error_code`: `TAMPERED_ARGUMENTS_DIGEST`
- `message`: the `errorDescription` string
- `error`: the same `errorDescription` string
- `exit_code`: `1`
- `exitCode`: `1`

An MCP `tools/call` returns a JSON-RPC `2.0` result with `isError` true. The text content is one JSON object, keys sorted, with `ok` false, `error_code` and `error.code` set to `TAMPERED_ARGUMENTS_DIGEST`, and `message` and `error.message` set to the same `errorDescription` string.

## Same code after the ticket is consumed

After a successful consume, `executeTicket` rebuilds an argument map from the ticket and hashes it again. A non-empty stored digest that differs from that hash throws the same `ServiceError.tamperedArgumentsDigest`. `Expected` is still the stored digest. `computed` is the hash of the rebuilt map. That path calls `invalidateTicket` with the reason `Tampered arguments digest detected.` and then throws.

The rebuilt map is:

- click: `refId` from the ticket, and `headed` when that metadata key is present
- set-value: `refId`, and `value` when that metadata key is present
- focus: `refId`
- type: `refId`, and `text` and `clearExisting` when those metadata keys are present
- press: `combo`, `app`, and `windowId` when those metadata keys are present
- any other action: an empty map, which hashes to `""`

A retry whose map does not match the stored digest returns at the pre-consume check, with the ticket still unconsumed.
