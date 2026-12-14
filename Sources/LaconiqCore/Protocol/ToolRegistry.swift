import Foundation

public protocol MCPToolFilter: Sendable {
    func isToolAllowed(_ toolName: String) -> Bool
}

public enum ToolRegistry {
    public static let allTools: [MCPTool] = [
        // 1. Status
        MCPTool(
            name: "desktop_status",
            description: "Show platform, CPU architecture, OS version, and whether accessibility control is trusted.",
            inputSchema: MCPToolInputSchema(
                properties: [:],
                required: [],
                additionalProperties: false
            ),
            readOnlyHint: true,
            destructiveHint: false
        ),
        // 2. Permissions
        MCPTool(
            name: "desktop_permissions",
            description: "Check whether accessibility control is trusted. promptIfNeeded defaults to false. Set it true to ask macOS to show the system prompt when control is not trusted.",
            inputSchema: MCPToolInputSchema(
                properties: [
                    "promptIfNeeded": MCPToolProperty(
                        type: "boolean",
                        description: "If true and accessibility control is not trusted, ask macOS to show the system prompt. Defaults to false."
                    )
                ],
                required: [],
                additionalProperties: false
            ),
            readOnlyHint: true,
            destructiveHint: false
        ),
        // 3. List Apps
        MCPTool(
            name: "desktop_list_apps",
            description: "List running applications that have a localized name, with PID, bundle ID, the active flag, and the hidden flag.",
            inputSchema: MCPToolInputSchema(
                properties: [:],
                required: [],
                additionalProperties: false
            ),
            readOnlyHint: true,
            destructiveHint: false
        ),
        // 4. List Windows
        MCPTool(
            name: "desktop_list_windows",
            description: "List on-screen windows at layer 0 that are at least 10 points wide and tall, with title, owner name, PID, and bounds.",
            inputSchema: MCPToolInputSchema(
                properties: [:],
                required: [],
                additionalProperties: false
            ),
            readOnlyHint: true,
            destructiveHint: false
        ),
        // 5. Snapshot
        MCPTool(
            name: "desktop_snapshot",
            description: "Capture one application's accessibility tree, bounded by depth and element count, and store @ref IDs for the session.",
            inputSchema: MCPToolInputSchema(
                properties: [
                    "app": MCPToolProperty(
                        type: "string",
                        description: "Application localized name, bundle ID, or numeric PID."
                    ),
                    "skeleton": MCPToolProperty(
                        type: "boolean",
                        description: "If true, filter out non-actionable intermediate groups. Defaults to false."
                    ),
                    "max_depth": MCPToolProperty(
                        type: "integer",
                        description: "Maximum tree depth to traverse (default 12, cap \(SnapshotOptions.maxDepthCap)).",
                        minimum: 1,
                        maximum: SnapshotOptions.maxDepthCap
                    ),
                    "max_elements": MCPToolProperty(
                        type: "integer",
                        description: "Maximum number of elements to capture (default 1000, cap \(SnapshotOptions.maxElementsCap)).",
                        minimum: 1,
                        maximum: SnapshotOptions.maxElementsCap
                    ),
                    "window": MCPToolProperty(
                        type: "string",
                        description: "Optional window ID to capture a single window instead of the whole application."
                    ),
                    "session_id": MCPToolProperty(
                        type: "string",
                        description: "Session identifier for persisting locators (default 'default')."
                    )
                ],
                required: ["app"],
                additionalProperties: false
            ),
            readOnlyHint: true,
            destructiveHint: false
        ),
        // 6. Click
        MCPTool(
            name: "desktop_click",
            description: "Press an element with AXPress or AXConfirm. No pointer click is sent. When approval is required, this returns a ticket instead of pressing.",
            inputSchema: MCPToolInputSchema(
                properties: [
                    "ref": MCPToolProperty(
                        type: "string",
                        description: "Element reference ID (e.g. '@s1:e2')."
                    ),
                    "headed": MCPToolProperty(
                        type: "boolean",
                        description: "Optional flag recorded on the approval ticket (defaults to false)."
                    ),
                    "approval_ticket": MCPToolProperty(
                        type: "string",
                        description: "Pre-approved ticket ID if resuming an action that previously required approval."
                    ),
                    "session_id": MCPToolProperty(
                        type: "string",
                        description: "Session identifier where the ref was captured (default 'default')."
                    )
                ],
                required: ["ref"],
                additionalProperties: false
            ),
            readOnlyHint: false,
            destructiveHint: true
        ),
        // 7. Type
        MCPTool(
            name: "desktop_type",
            description: "Type text into an element when typing is enabled. clearFirst clears the field first. When approval is required, this returns a ticket instead of typing.",
            inputSchema: MCPToolInputSchema(
                properties: [
                    "ref": MCPToolProperty(
                        type: "string",
                        description: "Element reference ID (e.g. '@s1:e2')."
                    ),
                    "text": MCPToolProperty(
                        type: "string",
                        description: "Text to type into the element."
                    ),
                    "clearFirst": MCPToolProperty(
                        type: "boolean",
                        description: "If true, clears existing field contents before typing."
                    ),
                    "approval_ticket": MCPToolProperty(
                        type: "string",
                        description: "Pre-approved ticket ID if resuming an action that previously required approval."
                    ),
                    "session_id": MCPToolProperty(
                        type: "string",
                        description: "Session identifier where the ref was captured (default 'default')."
                    )
                ],
                required: ["ref", "text"],
                additionalProperties: false
            ),
            readOnlyHint: false,
            destructiveHint: true
        ),
        // 8. Set Value
        MCPTool(
            name: "desktop_set_value",
            description: "Set an element's accessibility value without sending keystrokes. When approval is required, this returns a ticket instead of writing.",
            inputSchema: MCPToolInputSchema(
                properties: [
                    "ref": MCPToolProperty(
                        type: "string",
                        description: "Element reference ID (e.g. '@s1:e2')."
                    ),
                    "value": MCPToolProperty(
                        type: "string",
                        description: "New value to set."
                    ),
                    "approval_ticket": MCPToolProperty(
                        type: "string",
                        description: "Pre-approved ticket ID if resuming an action that previously required approval."
                    ),
                    "session_id": MCPToolProperty(
                        type: "string",
                        description: "Session identifier where the ref was captured (default 'default')."
                    )
                ],
                required: ["ref", "value"],
                additionalProperties: false
            ),
            readOnlyHint: false,
            destructiveHint: true
        ),
        // 9. Press
        MCPTool(
            name: "desktop_press",
            description: "Send one key combo to the named application. When window is set, that window must be focused. The combo is not sent to other apps. When approval is required, this returns a ticket instead of pressing.",
            inputSchema: MCPToolInputSchema(
                properties: [
                    "combo": MCPToolProperty(
                        type: "string",
                        description: "Key shortcut combination (e.g. 'cmd+c', 'return', 'tab')."
                    ),
                    "app": MCPToolProperty(
                        type: "string",
                        description: "Target application name or PID (required for keyboard targeting guardrails)."
                    ),
                    "window": MCPToolProperty(
                        type: "string",
                        description: "Optional target window id. When set, that window must be the focused window in the named application."
                    ),
                    "approval_ticket": MCPToolProperty(
                        type: "string",
                        description: "Pre-approved ticket ID if resuming an action that previously required approval."
                    )
                ],
                required: ["combo", "app"],
                additionalProperties: false
            ),
            readOnlyHint: false,
            destructiveHint: true
        ),
        // 10. Focus
        MCPTool(
            name: "desktop_focus",
            description: "Set the accessibility focused attribute on an element. When approval is required, this returns a ticket instead of focusing.",
            inputSchema: MCPToolInputSchema(
                properties: [
                    "ref": MCPToolProperty(
                        type: "string",
                        description: "Element reference ID (e.g. '@s1:e2')."
                    ),
                    "approval_ticket": MCPToolProperty(
                        type: "string",
                        description: "Pre-approved ticket ID if resuming an action that previously required approval."
                    ),
                    "session_id": MCPToolProperty(
                        type: "string",
                        description: "Session identifier where the ref was captured (default 'default')."
                    )
                ],
                required: ["ref"],
                additionalProperties: false
            ),
            readOnlyHint: false,
            destructiveHint: false
        ),
        // 11. Reject Ticket
        MCPTool(
            name: "desktop_reject_ticket",
            description: "Reject a pending approval ticket so it cannot be used.",
            inputSchema: MCPToolInputSchema(
                properties: [
                    "ticket_id": MCPToolProperty(
                        type: "string",
                        description: "Approval ticket ID to reject."
                    ),
                    "rejected_by": MCPToolProperty(
                        type: "string",
                        description: "Identity of the person rejecting."
                    ),
                    "reason": MCPToolProperty(
                        type: "string",
                        description: "Reason for ticket rejection."
                    )
                ],
                required: ["ticket_id"],
                additionalProperties: false
            ),
            readOnlyHint: false,
            destructiveHint: false
        ),
        // 12. Get Ticket
        MCPTool(
            name: "desktop_get_ticket",
            description: "Read a ticket's id, action, ref, role, status, target digest, arguments digest, and expiry. Typed text and field values are not included.",
            inputSchema: MCPToolInputSchema(
                properties: [
                    "ticket_id": MCPToolProperty(
                        type: "string",
                        description: "Approval ticket ID to inspect."
                    )
                ],
                required: ["ticket_id"],
                additionalProperties: false
            ),
            readOnlyHint: true,
            destructiveHint: false
        ),
        // 13. Diff Snapshots
        MCPTool(
            name: "desktop_diff_snapshots",
            description: "Capture a snapshot and compare it with the previous snapshot of that app in this process. Reports added, removed, and modified elements. The first capture has no prior snapshot.",
            inputSchema: MCPToolInputSchema(
                properties: [
                    "app": MCPToolProperty(
                        type: "string",
                        description: "Target application Name, PID, or bundle ID."
                    ),
                    "session_id": MCPToolProperty(
                        type: "string",
                        description: "Session identifier (default 'default')."
                    )
                ],
                required: ["app"],
                additionalProperties: false
            ),
            readOnlyHint: true,
            destructiveHint: false
        ),
        // 14. Find Elements
        MCPTool(
            name: "desktop_find_elements",
            description: "Capture a snapshot and return elements that match every filter that is set. A text filter must appear in both the title and the description. The response is the matches, not the whole tree.",
            inputSchema: MCPToolInputSchema(
                properties: [
                    "app": MCPToolProperty(
                        type: "string",
                        description: "Target application Name, PID, or bundle ID."
                    ),
                    "role": MCPToolProperty(
                        type: "string",
                        description: "Optional role filter (e.g. 'AXButton', 'AXTextArea', 'button')."
                    ),
                    "text": MCPToolProperty(
                        type: "string",
                        description: "Optional case-insensitive text. When set, both the title and the description must contain it."
                    ),
                    "value": MCPToolProperty(
                        type: "string",
                        description: "Optional case-insensitive text match in element value."
                    ),
                    "identifier": MCPToolProperty(
                        type: "string",
                        description: "Optional element accessibility identifier."
                    ),
                    "limit": MCPToolProperty(
                        type: "integer",
                        description: "Maximum number of results to return (default 25, cap 200).",
                        minimum: 1,
                        maximum: 200
                    ),
                    "session_id": MCPToolProperty(
                        type: "string",
                        description: "Session identifier (default 'default')."
                    )
                ],
                required: ["app"],
                additionalProperties: false
            ),
            readOnlyHint: true,
            destructiveHint: false
        ),
        // 15. Verify State
        MCPTool(
            name: "desktop_verify_state",
            description: "Compare a stored locator with the live element. expected_role is checked against the stored role. expected_value and expected_desc are not compared to live text. Outcomes are confirmed, not_completed, or outcome_unknown.",
            inputSchema: MCPToolInputSchema(
                properties: [
                    "ref": MCPToolProperty(
                        type: "string",
                        description: "Element reference ID (e.g. '@s1:e2')."
                    ),
                    "expected_role": MCPToolProperty(
                        type: "string",
                        description: "Optional role checked against the stored locator role, not a fresh accessibility read."
                    ),
                    "expected_value": MCPToolProperty(
                        type: "string",
                        description: "Optional substring checked case-insensitively against the live element value (refused on protected secure fields). When set, a missing locator returns not_completed."
                    ),
                    "expected_desc": MCPToolProperty(
                        type: "string",
                        description: "Optional substring checked case-insensitively against the live element description. When set, a missing locator returns not_completed."
                    ),
                    "session_id": MCPToolProperty(
                        type: "string",
                        description: "Session identifier (default 'default')."
                    )
                ],
                required: ["ref"],
                additionalProperties: false
            ),
            readOnlyHint: true,
            destructiveHint: false
        ),
        // 16. Session Status
        MCPTool(
            name: "desktop_session_status",
            description: "Read the session control state (available, agent_locked, human_takeover, or suspended) and the lock holder.",
            inputSchema: MCPToolInputSchema(
                properties: [
                    "session_id": MCPToolProperty(
                        type: "string",
                        description: "Session identifier (default 'default')."
                    )
                ],
                required: [],
                additionalProperties: false
            ),
            readOnlyHint: true,
            destructiveHint: false
        ),
        // 17. Human Takeover Handshake
        MCPTool(
            name: "desktop_human_takeover",
            description: "initiate pauses mutating actions until release. release resumes them and can store a checkpoint.",
            inputSchema: MCPToolInputSchema(
                properties: [
                    "action": MCPToolProperty(
                        type: "string",
                        description: "'initiate' or 'release'."
                    ),
                    "operator_id": MCPToolProperty(
                        type: "string",
                        description: "Identifier of the human operator."
                    ),
                    "reason": MCPToolProperty(
                        type: "string",
                        description: "Reason for taking over desktop control."
                    ),
                    "checkpoint": MCPToolProperty(
                        type: "string",
                        description: "Optional state checkpoint on release."
                    ),
                    "session_id": MCPToolProperty(
                        type: "string",
                        description: "Session identifier (default 'default')."
                    )
                ],
                required: ["action"],
                additionalProperties: false
            ),
            readOnlyHint: false,
            destructiveHint: false
        )
    ]
}
