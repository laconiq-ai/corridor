# Aliases

People read **LaconIQ Corridor**. The executable product is `laconiq-corridor`. [`scripts/install.sh`](../scripts/install.sh) copies that binary to `~/.local/bin/laconiq-corridor` and symlinks `~/.local/bin/corridor` to it. The typed command in help text is `corridor`. Verbs below are arguments to that binary. Tool names are the `name` field of `tools/call`.

## Tool call names

`tools/call` sends `params.name` through `MCPServerEngine.canonicalizeToolName`. The tool switch uses that result.

A name that already starts with `desktop_` is kept character for character. `desktop_get_ticket` selects the get-ticket tool. `desktop_get-ticket` stays `desktop_get-ticket`, and the switch has no case for it.

Any other name has each `-` replaced with `_`, and then `desktop_` is added at the front. The engine leaves spaces and slashes in place, so `get-ticket` and `get_ticket` both become `desktop_get_ticket`, while `mcp/get-ticket` becomes `desktop_mcp/get_ticket`.

| Call name | Name the switch sees |
| --- | --- |
| `get-ticket` | `desktop_get_ticket` |
| `get_ticket` | `desktop_get_ticket` |
| `desktop_get_ticket` | `desktop_get_ticket` |
| `list-apps` | `desktop_list_apps` |
| `list_apps` | `desktop_list_apps` |
| `set-value` | `desktop_set_value` |
| `set_value` | `desktop_set_value` |

`tools/list` publishes the seventeen names in `ToolRegistry.allTools`. Each published name uses the `desktop_` prefix and underscores. See [MCP tools](tools.md).

## Allowlist names

With a broker gate, `BrokerAllowlistGate.canonicalizeToolName` rewrites the engine name again. `EffectivePolicy.isToolAllowed` checks that second name. The tool switch still runs the engine name.

The gate rewrite trims whitespace. When the text contains `/`, it keeps the part after the first `/`. Otherwise, when the text contains `__`, it keeps the part after the first `__`. It then replaces each `-` with `_`, and adds `desktop_` when that prefix is missing.

`isToolAllowed` matches the rewritten name on the allowlist. It also matches the same name with `desktop_` added when the prefix is missing, the name with `desktop_` removed, and that remainder with each `_` turned into `-`. A tools-map key matches the rewritten name and the name with `desktop_` removed.

For a call the engine rewrote to `desktop_get_ticket`, an allowlist entry of `desktop_get_ticket`, `get_ticket`, or `get-ticket` permits it. A tools-map key of `desktop_get_ticket` or `get_ticket` permits it.

## Reading a ticket

`get-ticket`, `get_ticket`, and `ticket` read one approval ticket. Each spelling is a different entry point.

| Spelling | Entry | What runs |
| --- | --- | --- |
| `get-ticket` | `tools/call` name | `desktop_get_ticket` |
| `get_ticket` | `tools/call` name | `desktop_get_ticket` |
| `desktop_get_ticket` | registered tool and `tools/call` name | `desktop_get_ticket` |
| `ticket` | CLI verb | `corridor ticket <ticketId>` |

The MCP success object sets `command` to `get_ticket`. The CLI success object sets `command` to `ticket`. Both return a `RedactedTicketResponse`: ticket id, action, ref, role, status, target digest, arguments digest, created time, expiry, and the approve instruction. Typed text and the field value stay out of that object.

The CLI matches the verb exactly. `get-ticket` and `get_ticket` are unknown CLI verbs.

The tool reads the id from `ticket_id` or `ticketId`.

## Commands and tools

| Registered tool | Other `tools/call` names | CLI verb | MCP `command` | CLI `command` |
| --- | --- | --- | --- | --- |
| `desktop_status` | `status` | `status` | `status` | `status` |
| `desktop_permissions` | `permissions` | `permissions` | `permissions` | `permissions` |
| `desktop_list_apps` | `list_apps`, `list-apps` | `list-apps` | `list_apps` | `list-apps` |
| `desktop_list_windows` | `list_windows`, `list-windows` | `list-windows` | `list_windows` | `list-windows` |
| `desktop_snapshot` | `snapshot` | `snapshot` | `snapshot` | `snapshot` |
| `desktop_click` | `click` | `click` | `click` | `click` |
| `desktop_type` | `type` | `type` | `type` | `type` |
| `desktop_set_value` | `set_value`, `set-value` | `set-value` | `set_value` | `set-value` |
| `desktop_press` | `press` | `press` | `press` | `press` |
| `desktop_focus` | `focus` | `focus` | `focus` | `focus` |
| `desktop_reject_ticket` | `reject_ticket`, `reject-ticket` | `reject` | `reject_ticket` | `reject` |
| `desktop_get_ticket` | `get_ticket`, `get-ticket` | `ticket` | `get_ticket` | `ticket` |
| `desktop_diff_snapshots` | `diff_snapshots`, `diff-snapshots` | `diff` | `diff_snapshots` | `diff` |
| `desktop_find_elements` | `find_elements`, `find-elements` | `find` | `find_elements` | `find` |
| `desktop_verify_state` | `verify_state`, `verify-state` | `verify` | `verify_state` | `verify` |
| `desktop_session_status` | `session_status`, `session-status` | `session-status` | `session_status` | `session-status` |
| `desktop_human_takeover` | `human_takeover`, `human-takeover` | `takeover`, `release-takeover` | `human_takeover` | `takeover` or `release-takeover` |

`doctor` is a CLI verb. Its envelope `command` is `doctor`. The registry has no doctor tool.

`approve` is a CLI verb. A person runs `corridor approve <ticketId>`, and the envelope `command` is `approve`. The dispatcher also has a case named `desktop_approve_ticket`. That case refuses the call. `tools/call` names `approve_ticket` and `approve-ticket` reach that refusal. The registry omits `desktop_approve_ticket`.

`mcp` and the global option `--mcp` both start the MCP server.

`help`, `--help`, and `-h` print help. `version`, `--version`, and `-v` print the version.

## Takeover

`desktop_human_takeover` requires `action`. After lowercasing, `initiate` and `takeover` both call `initiateTakeover`. `release` calls `releaseTakeover`.

The CLI uses two verbs for that tool: `takeover` and `release-takeover`.

## Tool arguments

The dispatcher accepts either spelling.

| Tools | Spellings |
| --- | --- |
| click, type, set value, focus, verify | `ref` or `refId` |
| click, type, set value, press, focus | `approval_ticket` or `approvalTicket` |
| snapshot, click, type, set value, focus, diff, find, verify, session status, takeover | `session_id` or `sessionId` |
| reject ticket, get ticket | `ticket_id` or `ticketId` |
| reject ticket | `rejected_by` or `rejectedBy` |
| snapshot | `max_depth` or `maxDepth`; `max_elements` or `maxElements` |
| type | `clearFirst` or `clear` |
| press | `combo` or `keys`; `window` or `windowId` |
| verify | `expected_role` or `expectedRole`; `expected_value` or `expectedValue`; `expected_desc` or `expectedDesc` |
| takeover | `operator_id` or `operatorId` |

The audit record for a call also reads `ref` or `refId`, and `targetDigest` or `target_digest`.

When click, type, set value, press, or focus returns `approval_required`, the payload writes both `ticketId` and `ticket_id`, both `refId` and `ref_id`, both `targetDigest` and `target_digest`, and both `expiresAt` and `expires_at`.

## CLI options that share a meaning

The token scan, before the verb is parsed, treats these tokens as one option:

| Option | Spellings |
| --- | --- |
| Typing | `--enable-keyboard`, `--allow-physical-keyboard`, `-k` |
| Session | `--session`, `-s`, `--session=<id>`, `-s=<id>` |
| Format | `--format`, `-f`, `--format=<value>`, `-f=<value>` |

The format tokens are accepted, and the value after `--format` or `-f` is discarded. Output stays JSON.

Inside a command, these long options set the same field:

| Command | Spellings | Field |
| --- | --- | --- |
| `snapshot` | `--depth`, `--max-depth` | depth |
| `snapshot` | `--skeleton`, `--interactive-only` | skeleton |
| `snapshot`, `click`, `type`, `set-value` | `--session-id` | session, along with the global session spellings |

`snapshot` also lists `-s` as a short form of `--skeleton`. The token scan already consumes a bare `-s` as the session, and the following token is the session id.

## Press words

`KeyModifier.parse` folds these words onto one modifier. The match is lowercased and trimmed.

| Modifier | Words |
| --- | --- |
| command | `cmd`, `command`, `super`, `win`, `meta` |
| option | `opt`, `option`, `alt` |
| control | `ctrl`, `control` |
| function | `fn`, `function` |
| shift | `shift` |

On macOS, the key-code map sends one key for each pair: `return` and `enter`, `delete` and `backspace`, `escape` and `esc`.

## Notifications

A notification with no `id` shares one handler per pair:

| Handler | Method names |
| --- | --- |
| Mark the server initialized | `notifications/initialized`, `initialized` |
| Record a cancellation | `notifications/cancelled`, `$/cancelRequest` |

Request methods `initialize`, `ping`, `tools/list`, and `tools/call` each have one spelling.
