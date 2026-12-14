# Schema aliases and bounds

People read LaconIQ Corridor.

Schemas live in `ToolRegistry`. The MCP handler is `dispatchToolExecution` in `MCPToolDispatcher` (`extension MCPServerEngine`). Every published tool schema sets `additionalProperties` to `false`.

## Enforced schema bounds

- `desktop_snapshot` declares `max_depth` (`1...50`, shared via `SnapshotOptions.maxDepthCap`), `max_elements` (`1...1000`, shared via `SnapshotOptions.maxElementsCap`), and optional `window`. Both `SnapshotOptions`, `AXElementReader`, and `MockAccessibilityDriver.captureSnapshot` clamp traversal to `maxElementCount`.
- `desktop_find_elements` declares `limit` with `minimum: 1` and `maximum: 200` (default `25`), and `MCPToolDispatcher` clamps incoming values to `1...200`.
- `desktop_click` declares optional `headed`, and `desktop_focus` declares optional `approval_ticket` matching `corridor focus <refId> --approval-ticket <ticketId>`.
- `desktop_verify_state` evaluates `expected_role`, `expected_value` (refusing protected secure fields), and `expected_desc` case-insensitively against the live element, returning `not_completed` when any `expected_*` check is requested and the locator is missing.

## Handler parameter aliases

For direct internal or legacy callers that do not pre-filter against `additionalProperties: false`, `MCPToolDispatcher` also accepts these camelCase and shorthand spellings:

- `maxDepth` alongside `max_depth`, and `maxElements` alongside `max_elements`
- `windowId` alongside `window` on `desktop_snapshot` and `desktop_press`
- `sessionId` alongside `session_id`, `refId` alongside `ref`, and `approvalTicket` alongside `approval_ticket`
- `clear` alongside `clearFirst` on `desktop_type`, and `keys` alongside `combo` on `desktop_press`
- `ticketId` alongside `ticket_id`, `rejectedBy` alongside `rejected_by`, and `operatorId` alongside `operator_id`
- `expectedRole`, `expectedValue`, and `expectedDesc` alongside `expected_role`, `expected_value`, and `expected_desc`
- `takeover` as an `action` value alias for `initiate` on `desktop_human_takeover`
