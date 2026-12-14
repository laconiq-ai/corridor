# Audit log

LaconIQ Corridor appends one JSON line to `audit.jsonl` in `$TMPDIR/laconiq-corridor-<uid>`. When `TMPDIR` is unset, that directory is under `/tmp`. `<uid>` is the numeric user id of the process. `AuditEmitter.emit` writes the line. The JSON names are the `AuditEvent` property names.

Redaction applies to tool arguments and to `sanitizedSummary`. A removed value is stored as `[REDACTED]`.

`emit` converts each argument with `safeLogValue`. It sanitizes a caller-supplied summary with `sanitizeSummaryValue`, and that summary value is the one kept when the same key is also an argument. Scrubbed argument strings fill keys the summary left empty. `argumentsDigest` is `ApprovalTicket.computeArgumentsDigest` over those scrubbed strings: keys sorted, each entry `key=value`, entries joined by `&`, then SHA-256. With no arguments, `argumentsDigest` is absent. With an empty summary map, `sanitizedSummary` is absent.

A key is sensitive when its lowercased name contains any of these substrings:

`text`, `value`, `secret`, `token`, `password`, `passcode`, `credential`, `ssn`, `api_key`, `auth`, `private`, `title`, `desc`, `description`, `label`, `window`, `content`, `input`, `query`, `message`, `checkpoint`, `reason`.

The value for a sensitive key is `[REDACTED]`. This still applies when the lowercased key is also on the verbatim list.

For a key that is not sensitive:

- A boolean is `true` or `false`. A Core Foundation boolean boxed as `NSNumber` uses this rule.
- Any other `NSNumber` is kept only when the lowercased key is verbatim, and the stored text is `stringValue`.
- A string is kept only when the lowercased key is verbatim, `String.count` is at most 256, and the string does not contain `UIElementNode` or `"children":`.

Any other argument value is `[REDACTED]`. That includes an array, a dictionary, and null. A caller summary is already a string, so it uses the sensitive-key rule, the screen-dump check, the verbatim-key check, and the 256-character limit.

The verbatim list is an exact match on the lowercased key:

`ref`, `refid`, `session`, `session_id`, `sessionid`, `app`, `action`, `role`, `skeleton`, `headed`, `max_depth`, `maxdepth`, `max_elements`, `maxelements`, `limit`, `ticket_id`, `ticketid`, `approval_ticket`, `approvalticket`, `promptifneeded`, `clear`, `clearfirst`, `clearexisting`, `expected_role`, `expectedrole`, `operator_id`, `operatorid`, `combo`, `identifier`, `element_count`, `elementcount`, `status`, `outcome`, `error_code`, `errorcode`, `pid`.

## Fields copied beside the summary

`MCPServerEngine` passes the tool-call arguments into `emit` when a call is denied, requested, completed, or failed. When the value is a string, it also copies `ref` or `refId` to the event field `refId`, and `targetDigest` or `target_digest` to the event field `targetDigest`. When a broker context is present, `fencingToken` on the event is that context's `fencingToken`. Those three event fields keep the original values. In `sanitizedSummary`, `ref` and `refId` are verbatim names, so a string of at most 256 characters with no screen dump is kept. `targetDigest` and `target_digest` are outside the verbatim list, so their summary strings are `[REDACTED]`. A key whose lowercased name contains `token` is `[REDACTED]` in the summary, including a fencing token passed as an argument.

For a completed `desktop_snapshot`, `extractSanitizedSummary` reads `data` and, when the value is present, sets `element_count` from `elementCount` or `element_count`, `max_depth` from `maxDepth` or `max_depth`, and `app` from `app`. That map is the caller summary, so `sanitizeSummaryValue` still runs on it. Other completed tools pass no summary. `sanitizedSummary` is then the scrubbed arguments, and it is absent when the argument map is empty.
