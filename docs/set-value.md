# Set a value

People read **LaconIQ Corridor**.

LaconIQ Corridor writes one string onto an accessibility element named by a snapshot `@ref`. The terminal command is `corridor set-value`. The MCP tool is `desktop_set_value`. A tools/call named `set-value` or `set_value` is canonicalized to `desktop_set_value` before it runs. The command and `corridor mcp` both require approval for this write. The first call stores a ticket and leaves the element unchanged. A person approves that ticket in a terminal. The same ref and the same string are sent again with the ticket, and that retry writes the accessibility value.

```mermaid
flowchart LR
  Call["Call set-value"] --> Resolve["Resolve element ref"]
  Resolve --> Store["Store approval ticket"]
  Store --> Person["Person approves ticket"]
  Person --> Retry["Retry the same value"]
  Retry --> Check["Check digests and element"]
  Check --> Write["Write accessibility value"]
```

Shared approve, reject, and lifetime rules are in [Approval](approval.md). This page is the set-value path and the bytes that path stores.

## Terminal

```sh
corridor set-value @s1:e2 hello
```

Help describes the command as `Set an accessibility value without keystrokes`. The ref is a positional argument, or `--ref` / `-r`. The value is `--value` / `-v`, or the remaining positional words joined with spaces. The session is `--session`, `-s`, or `--session-id`. An omitted session is `default`. The retry ticket is `--approval-ticket` / `-t`.

`CLIRunner` builds `DesktopService` with `requireApprovalForMutations` true. `setValue` checks that the session is free of human takeover, loads the ref from that session, and stores the ticket. A missing ref is `ELEMENT_NOT_FOUND` and exit `3`, and no ticket is written. A session whose control state is `human_takeover` is `HUMAN_TAKEOVER_ACTIVE` and exit `1`. The message names the session and tells a person to run `corridor release-takeover --session <sessionId>`, then retry. That stop happens before a ticket is stored.

The pause exits `5`. Standard error is:

`[WARN] Action 'set-value' requires human approval. Ticket created: <ticketId>`

Standard output is JSON with `ok` false and `status` `approval_required`. It includes `ticketId`, `action` (`set-value`), `refId`, `role`, `targetDigest`, `argumentsDigest`, `expiresAt`, and `instructions`. The same id, ref, digests, and expiry are also present as `ticket_id`, `ref_id`, `target_digest`, `arguments_digest`, and `expires_at`. The instructions string is:

`A person runs 'corridor approve <ticketId>' in a terminal, then retries the same action with approval_ticket.`

Approve, then retry with the same ref and the same value:

```sh
corridor approve <ticketId>
corridor set-value @s1:e2 hello --approval-ticket <ticketId>
```

`corridor approve` records approver `cli_operator` unless `--by` sets another name. Approval marks the ticket `approved` and leaves the element unchanged. A confirmed write exits `0` and prints an envelope with `ok` true and `command` `set-value`.

## MCP tool

`desktop_set_value` is tool 8 in [MCP tools](tools.md). The registry description is: `Set an element's accessibility value without sending keystrokes. When approval is required, this returns a ticket instead of writing.`

`readOnlyHint` is false. `destructiveHint` is true. The schema requires `ref` and `value`. Optional fields are `approval_ticket` and `session_id`. `additionalProperties` is false. The handler also accepts `refId`, `approvalTicket`, and `sessionId`. A missing `ref` or `value` is `MISSING_ARGUMENT`, with usage `Parameters 'ref' and 'value' are required`.

`corridor mcp` sets `requireApprovalForMutations` to true, so the first call follows the same `setValue` path as the terminal. The tool result has `isError` false. The JSON text inside it has `ok` false and `status` `approval_required`, plus `ticketId`, `ticket_id`, `action`, `refId`, `ref_id`, `targetDigest`, `target_digest`, `message`, `expiresAt`, `expires_at`, and `instructions`. The message is `Action 'set-value' requires approval before execution.` The action is `set-value`. The instructions string matches the terminal.

```json
{"ref": "@s1:e2", "value": "hello"}
```

`desktop_approve_ticket` is rejected. MCP tools cannot approve tickets. A person runs the terminal approve command, then the caller retries:

```json
{"ref": "@s1:e2", "value": "hello", "approval_ticket": "<ticketId>", "session_id": "default"}
```

A finished MCP call returns `ok` true and `command` `set_value`. The `data` object is the action result.

## The approval ticket

The ticket action is `set-value`. `setValue` passes arguments `refId` and `value`, and metadata that already contains `value`. `createApprovalTicket` copies every argument into metadata, so the stored metadata holds both `refId` and `value` as plaintext. `callerId` and `spaceId` stay empty on this path, because `setValue` does not pass them.

The store then adds `createdAtIso`, `createdPid`, and `sessionId` to metadata. The ticket id is a UUID. Status starts as `pending`. `createdAt` and `expiresAt` are Unix seconds. `expiresAt` is `createdAt` plus `900` seconds, the store default from `CorridorIdentity.expiryWindow`. The embedded locator’s `expiresAt` is raised to at least that same instant.

`targetDigest` is SHA-256 of the locator canonical string `bundleId|windowId|path|role|subrole|identifier|titleHash`. A missing part is an empty string. `path` is `pathIndices` joined with `/`. The value is outside that string.

`argumentsDigest` is SHA-256 of the argument pairs sorted by key, each written `key=value`, joined with `&`. For this action that canonical string is `refId=<refId>&value=<value>`. The ticket has no separate arguments field. The pair lives in `argumentsDigest` and again inside `metadata`.

Creating the ticket also extends the session locator in `session-<sessionId>.json` until `expiresAt`, so the retry can still resolve the ref.

On approve, status becomes `approved`, `approvedBy` records the approver, and metadata gains `approvedAt`. A `--by` name is also copied to `metadata.approvedBy`. On a successful consume, status becomes `consumed`, and metadata gains `consumedAt` and `consumedByPid`. `metadata.value` stays in the file.

`corridor ticket <ticketId>` and `desktop_get_ticket` return the redacted view: `ticket_id`, `action`, `ref_id`, `role`, `status`, `target_digest`, `arguments_digest`, `created_at`, `expires_at`, and `instructions`. Help for the terminal command says typed text is omitted. That view also leaves out `metadata`, so the string stays in the file and stays out of the inspection response. A pending ticket past `expiresAt` is reported as `expired` while the file still says `pending`.

## What the file holds

The file is `$TMPDIR/laconiq-corridor-<uid>/approvals/ticket-<ticketId>.json`. `<uid>` is the numeric user id of the process. When `TMPDIR` is unset, the directory is under `/tmp`. The approvals directory is mode `0700`, owned by that user, and has to be a real directory. The ticket file is mode `0600`. The write is a temp file in that directory, then a rename. Keys are sorted.

The JSON object stores:

| Field | What set-value writes |
| --- | --- |
| `ticketId` | UUID |
| `action` | `set-value` |
| `targetDigest` | SHA-256 of the locator canonical string |
| `argumentsDigest` | SHA-256 of `refId=<refId>&value=<value>` |
| `refId` | The snapshot ref |
| `locator` | The full element locator, with expiry raised to the ticket |
| `status` | `pending`, then `approved`, then `consumed` |
| `createdAt`, `expiresAt` | Unix seconds; expiry is 15 minutes later |
| `sessionId` | The session that held the ref, or `default` |
| `callerId`, `spaceId` | Empty for this call |
| `metadata.value` | The plaintext string to write |
| `metadata.refId` | The same ref |
| `metadata.createdAtIso` | ISO-8601 creation time |
| `metadata.createdPid` | Process id that created the ticket |
| `metadata.sessionId` | The same session id |

The locator fields in that file are `refId`, `targetPid`, `bundleId`, `processStartTime`, `windowId`, `rootKind`, `pathIndices`, `role`, `subrole`, `identifier`, `titleHash`, `isSecure`, `createdAt`, and `expiresAt`. `titleHash` is the hash captured with the snapshot.

The matching element ref stays in `$TMPDIR/laconiq-corridor-<uid>/session-<sessionId>.json`. That session file is what the first call reads. The ticket carries its own copy of the locator so the retry can verify the same target.

`corridor mcp` also appends audit lines to `$TMPDIR/laconiq-corridor-<uid>/audit.jsonl`. Each line names the tool `desktop_set_value` and the action `set_value`, and it stores an arguments digest. Before that digest is computed, a key whose name contains `value` is replaced with `[REDACTED_LENGTH_<count>]`. The audit line keeps that placeholder in `sanitizedSummary`. The ticket’s `argumentsDigest` is the hash of the real `refId` and `value`. That audit file is written by the MCP launch.

## Retry checks

The retry sends `expectedAction` `set-value`, the same ref, and `expectedArguments` `refId` plus `value`. Those checks run before the ticket is consumed. A different action, ref, or session is exit `2` (`ACTION_MISMATCH`, `TARGET_MISMATCH`, or `SESSION_SCOPE_MISMATCH`). A value whose hash differs from `argumentsDigest` is `TAMPERED_ARGUMENTS_DIGEST` and exit `1`. The ticket stays unused after those failures.

When a caller id or space id is present on both the ticket and the request, they have to match. This path stores neither, so that check has nothing to compare. The MCP retry still passes the broker conversation id and space id into that check.

Consume accepts status `approved` inside the 15-minute window. `pending`, `rejected`, `expired`, `consumed`, and `invalidated` are refused. A consumed ticket cannot be used again. After consume, the service rebuilds `refId` and `value` from the ticket and checks `argumentsDigest` again. It then runs the live element check. A failed live check invalidates the ticket. The write uses `metadata.value`.

## What gets written

On macOS, `performSetValue` checks the live element, resolves the ref, and calls `AXUIElementSetAttributeValue` with `kAXValueAttribute` and that string. A successful write returns outcome `confirmed`, action `set-value`, `sideEffectState` `confirmed`, and `isRetryable` false. The message is `Successfully set value on element '<refId>'.` Metadata holds `refId` and `role`. `durationMs` is how long that attribute write took.

A failed attribute write is `ACTION_FAILED`. The reason is `Failed to set accessibility value attribute on '<refId>' (AXError: <raw>).`

The live check refuses an expired locator, a process that has exited or been recycled, a closed window, a modal covering a different window, a path index that is gone, or a role, subrole, identifier, or title hash that no longer matches. That failure is `TARGET_VERIFICATION_FAILED`.

With `--mock`, the in-memory element stores the string, and the mock driver records an action `set-value` whose payload is that string.

Set-value is the path that writes the accessibility value while keyboard injection is off. The keyboard-disabled text points here: `set-value writes the accessibility value without keystrokes.`
