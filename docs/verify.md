# Verify

LaconIQ Corridor compares one stored element locator with the live element. The command is `corridor verify`. The MCP tool is `desktop_verify_state`. Both call `DesktopService.verifyState`. The tool is read-only (`readOnlyHint` true, `destructiveHint` false). The `corridor` binary still requires an approval ticket for click, type, set-value, press, and focus.

The help line is `Compare a stored locator with the live element`.

## Command

```sh
corridor verify <refId> [--expected-role <role>] [--expected-value <text>] [--expected-desc <text>]
```

The ref is the positional argument, or `--ref <refId>` / `-r <refId>`. `--expected-role`, `--expected-value`, and `--expected-desc` have no short form. The `=` forms work: `--expected-role=<role>`, `--expected-value=<text>`, `--expected-desc=<text>`.

`--session <id>`, `-s <id>`, `--session=<id>`, and `-s=<id>` are read on the launch, before the verb. The default is `default`. `verifyState` loads that session id only.

A missing ref exits `2`. The JSON error code is `INVALID_ARGUMENTS`, and the message is `Missing required argument: <refId>`.

A finished check exits `0`. `not_completed` and `outcome_unknown` are values of `data.outcome`. Standard error stays quiet on that path. `--mock` still prints the usual launch line, `[INFO] Running with MockAccessibilityDriver (--mock engaged).`

On macOS the live read is `MacOSAccessibilityDriver`. `--mock` is `MockAccessibilityDriver`. Any other platform uses `UnverifiedAccessibilityDriver`. That driver throws, and a locator that did load comes back as `outcome_unknown`.

## Result

Standard output is one JSON object and a newline. The encoder pretty-prints and sorts keys. `ok` is true. `command` is `verify`. `data` is the result:

- `outcome` is `confirmed`, `not_completed`, or `outcome_unknown`.
- `target_ref_id` is the ref that was checked.
- `message` is the sentence for that branch, quoted below.
- `verified_state` is a map of strings. The keys depend on the branch.
- `duration_ms` is how long that call took, in milliseconds.

A live element whose stored role satisfies `expected_role` (or where `expected_role` was omitted) prints this shape. The `duration_ms` number is the measured time for the call.

```json
{
  "command" : "verify",
  "data" : {
    "duration_ms" : 1.5,
    "message" : "Element '@s1:e2' state confirmed: live and verified.",
    "outcome" : "confirmed",
    "target_ref_id" : "@s1:e2",
    "verified_state" : {
      "role" : "AXButton",
      "status" : "live"
    }
  },
  "ok" : true
}
```

## Outcome

`verifyState` asks the reference store for the ref in the selected session.

Any failure to return a locator takes the absent branch, and the driver is not called. That covers a missing session, a missing ref, a session id the store rejects, an expired session, and an expired locator. The store's lifetime is 15 minutes (`900` seconds), the same window as an approval ticket. A locator is expired when the current time is past its `expiresAt`. An expired session file is deleted during that load. The result still uses the absent messages below. This command does not surface `LOCATOR_EXPIRED` or `SESSION_EXPIRED`.

`expected_role` and `expected_value` decide the absent outcome. A present value counts, including an empty string. `expected_desc` is accepted and left unused, so it leaves this branch unchanged.

- Both unset: `confirmed`. Message: `Target element '<ref>' confirmed absent from session.` `verified_state.status` is `absent`.
- Either one set: `not_completed`. Message: `Target locator '<ref>' not found in session '<session>'.` `verified_state.status` is `locator_not_found`.

When a locator comes back, the driver runs `verifyElement`.

A thrown driver error is `outcome_unknown`. Message: `Verification could not complete due to driver error: <description>.` `verified_state.error` is that description.

The driver result counts as verified only when its status is `verified` or `valid`.

An unverified result:

- `expected_role` and `expected_value` are both unset, and the status is `target_not_found`, `window_closed`, or `app_terminated`: `confirmed`. Message: `Target element '<ref>' confirmed dismissed (<status>).` `verified_state.status` is that status.
- Any other unverified status, and those three statuses when `expected_role` or `expected_value` is set: `not_completed`. Message: `Target element '<ref>' live verification failed: <reason>.` `verified_state.status` is the driver status. `<reason>` is the driver's reason string.

On macOS a process that has left is `process_exited`. That status takes the `not_completed` row. The confirmed-dismissal list also names `app_terminated` and the status enum includes `target_moved`. The Mac driver returns neither of those two.

A verified result sets `verified_state` to `status` `live` and `role` set to the role stored on the locator.

- `expected_role` is set, and the stored role does not contain that string under a case-insensitive comparison: `not_completed`. Message: `Element '<ref>' state mismatch: role expected '<expected>', actual '<stored role>'.` `verified_state` still has `status` `live` and the stored role.
- Otherwise: `confirmed`. Message: `Element '<ref>' state confirmed: live and verified.`

The live accessibility role has already been required to equal the stored role, character for character. `expected_role` is this later contains-check against the stored role. `expected_value` and `expected_desc` are left unused on this path. The success `verified_state` carries the stored role and `live`. It does not carry the live title, value, or description.

`verifyState` does not consult the session lock, so a human takeover does not change this result.

## Live check on macOS

`MacOSAccessibilityDriver.verifyElement` stops at the first failing step. A pass returns status `verified`, reason `Target verified successfully matching locator digest.`, and registers the live element under that ref. The digest is the locator's canonical target string: bundle id, window id, child path, role, subrole, identifier, and title hash, separated by `|`.

1. The locator's `expiresAt` is already past: `target_not_found`, reason `Locator has expired. Capture a fresh snapshot.` The store rejects an expired locator before this command reaches the driver, so a normal `corridor verify` hits the absent branch instead of this reason.
2. The PID is not running: `process_exited`.
3. The stored process start time is greater than `0` and differs from the live start time by more than `0.001` seconds: `process_recycled`. If the locator stores a bundle id and the live bundle id differs: `process_recycled`.
4. The window list cannot be read, or it is empty: `window_closed`. That read sets a 2 second accessibility messaging timeout. When the frontmost window is modal, the app has another window, and the locator's window id is not the modal's id: `target_mutated`. The reason names the modal title, or `Modal Dialog` when the title is missing.
5. A window-rooted locator must find its window id, or the status is `window_closed`. With no window id, the root is the first window. An application-rooted locator uses the application element.
6. Each stored child index must exist at that depth. A missing index is `target_not_found`. The reason says the path index does not exist in the live hierarchy.
7. The live role must equal the stored role, or `target_changed`. A missing role attribute is treated as `AXUnknown`. When the locator stores a subrole, it must equal the live subrole. When it stores an identifier, it must equal the live identifier. When it stores a title hash, that hash must equal the hash of the live title. A miss is `target_changed`. The reason quotes the expected and live values.

## Mock

`--mock` uses the same `verifyState` outcome rules. `MockAccessibilityDriver.verifyElement` reads its in-memory tree:

- No app with the locator PID: `process_exited`.
- The bundle id differs, or the process start time differs: `process_recycled`. Start times are compared for equality, including a stored start time of `0`.
- Windows whose id is not the locator's window id are skipped. A missing node at the stored path: `target_not_found`.
- The role differs, or a stored identifier differs from the node's id: `target_changed`.
- A stored title hash differs from the node's title hash: `target_changed`.
- A match returns status `valid` and reason `Target verified successfully.` `valid` counts as verified, so the outcome section above treats it like `verified`.
- No window matched: `window_closed`.

The mock read skips expiry, modal occlusion, and subrole.

## MCP

Call `desktop_verify_state`. A name without the `desktop_` prefix is prefixed, and `-` in that name becomes `_`, so `verify_state` and `verify-state` reach the same tool.

Required: `ref`. Optional: `expected_role`, `expected_value`, `expected_desc`, `session_id`. The dispatch also accepts `refId`, `expectedRole`, `expectedValue`, `expectedDesc`, and `sessionId`. An omitted session uses `default`.

A missing `ref` is a tool error (`isError` true), code `MISSING_ARGUMENT`. The message begins `MISSING_ARGUMENT: Missing required argument 'ref'.`

A finished check is `isError` false. The text content is sorted JSON with `ok` true, `command` `verify_state`, and `data` holding the same result fields as the command. `not_completed` and `outcome_unknown` stay in that payload.

The registry description is: `Compare a stored locator with the live element. expected_role is checked against the stored role. expected_value and expected_desc are not compared to live text. Outcomes are confirmed, not_completed, or outcome_unknown.`

## Other live checks

Click, type, set-value, and focus call `verifyElement` on a direct run, and an approved retry of those actions calls it again. The `corridor` binary sets `requireApprovalForMutations`, so the first call returns `approval_required` and does not run the live check. After `corridor approve <ticketId>`, the retry throws `TARGET_VERIFICATION_FAILED` when the element is unverified, and it invalidates the ticket. That error is separate from this command's `confirmed`, `not_completed`, and `outcome_unknown` result. An approved press skips `verifyElement`.
