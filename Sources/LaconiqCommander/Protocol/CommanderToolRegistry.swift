import Foundation
import LaconiqCore

/// Canonical MCP tool definitions for LaconIQ Corridor Phase 4 (`LaconiqCommander`)
/// and opt-in v1.3 non-authoritative Workspace Memory (`--enable-memory`).
public enum CommanderToolRegistry {
    private static let sessionProp = prop(
        "string",
        "Logical commander session identifier scoping approval tickets and child processes."
    )
    private static let ticketProp = prop(
        "string",
        "Single-use approval ticket identifier authorizing a gated operation."
    )

    public static let allTools: [MCPTool] = [
        makeTool(
            name: CommanderToolNames.fsRead,
            description: "Read bytes or UTF-8 text from a jailed file inside an allowed root directory (<= 2 MiB per call).",
            properties: [
                "path": prop("string", "File path relative to or inside an allowed root."),
                "offset": prop("integer", "Zero-based byte offset to start reading from.", minimum: 0),
                "length": prop("integer", "Maximum number of bytes to read.", minimum: 1, maximum: 2_097_152),
                "session_id": sessionProp
            ],
            required: ["path"], readOnly: true, destructive: false, idempotent: true
        ),
        makeTool(
            name: CommanderToolNames.fsStat,
            description: "Inspect metadata, byte size, permissions, and SHA-256 digest of a jailed path.",
            properties: [
                "path": prop("string", "Target file or directory path inside an allowed root."),
                "session_id": sessionProp
            ],
            required: ["path"], readOnly: true, destructive: false, idempotent: true
        ),
        makeTool(
            name: CommanderToolNames.fsList,
            description: "List directory entries inside an allowed root with bounded depth and optional glob filtering.",
            properties: [
                "path": prop("string", "Directory path inside an allowed root (defaults to '.')."),
                "max_depth": prop("integer", "Maximum traversal depth (defaults to 3).", minimum: 1, maximum: 16),
                "glob": prop("string", "Optional filename glob filter such as '*.swift'."),
                "session_id": sessionProp
            ],
            readOnly: true, destructive: false, idempotent: true
        ),
        makeTool(
            name: CommanderToolNames.fsSearch,
            description: "Search UTF-8 text files inside an allowed root by literal pattern or regular expression.",
            properties: [
                "pattern": prop("string", "Literal substring or regular expression to match."),
                "path": prop("string", "Subdirectory or file path inside an allowed root (defaults to '.')."),
                "is_regex": prop("boolean", "Interpret pattern as a regular expression when true."),
                "max_results": prop("integer", "Maximum matches to return (defaults to 100).", minimum: 1, maximum: 500),
                "session_id": sessionProp
            ],
            required: ["pattern"], readOnly: true, destructive: false, idempotent: true
        ),
        makeTool(
            name: CommanderToolNames.fsWrite,
            description: "Atomically write or append UTF-8 or Base64 data to a non-secret file inside an allowed root (up to 64 MiB; creates missing parent directories automatically).",
            properties: [
                "path": prop("string", "Destination file path inside an allowed root."),
                "content": prop("string", "Payload encoded as UTF-8 text or Base64."),
                "encoding": prop("string", "Content encoding ('utf-8' or 'base64').", enumValues: ["utf-8", "base64"]),
                "mode": prop("string", "Write mode ('rewrite' replaces atomically, 'append' appends atomically; defaults to 'rewrite').", enumValues: ["rewrite", "append"]),
                "append": prop("boolean", "Append to existing file instead of replacing when true."),
                "overwrite": prop("boolean", "Overwrite existing file when true (defaults to true)."),
                "session_id": sessionProp,
                "approval_ticket": ticketProp
            ],
            required: ["path", "content"], readOnly: false, destructive: true, idempotent: true
        ),
        makeTool(
            name: CommanderToolNames.fsEdit,
            description: "Atomically replace text in an existing jailed file verified by expected SHA-256.",
            properties: [
                "path": prop("string", "Target file path inside an allowed root."),
                "old_text": prop("string", "Exact existing text span to replace."),
                "new_text": prop("string", "Replacement text span."),
                "expected_sha256": prop("string", "Expected lowercase hex SHA-256 digest before editing."),
                "replace_all": prop("boolean", "Replace all occurrences when true; otherwise require unique match."),
                "session_id": sessionProp,
                "approval_ticket": ticketProp
            ],
            required: ["path", "old_text", "new_text", "expected_sha256"], readOnly: false, destructive: true, idempotent: false
        ),
        makeTool(
            name: CommanderToolNames.procStart,
            description: "Start a policy-gated child process with scrubbed environment inside an allowed root. PATH includes Homebrew, /usr/local/bin and ~/.local/bin. Writes are allowed inside the allowed roots; package manager and compiler caches go to a private Corridor cache folder. For swift build add --disable-sandbox (macOS does not allow a sandbox inside a sandbox). Run /bin/ps directly (not through a shell) to list processes; -e and -E are not allowed.",
            properties: [
                "executable": prop("string", "Executable name or path to launch."),
                "arguments": MCPToolProperty(type: "array", description: "Command-line argument strings."),
                "cwd": prop("string", "Working directory inside an allowed root (defaults to '.')."),
                "pty": prop("boolean", "Allocate a pseudoterminal for interactive output when true."),
                "ttl_seconds": prop("integer", "Maximum lifetime in seconds before termination (default 300, up to 8 hours).", minimum: 1, maximum: 28800),
                "session_id": sessionProp,
                "approval_ticket": ticketProp
            ],
            required: ["executable"], readOnly: false, destructive: true, idempotent: false, openWorld: true
        ),
        makeTool(
            name: CommanderToolNames.procStdin,
            description: "Write UTF-8 text to standard input of a running managed process.",
            properties: [
                "proc_session_id": prop("string", "Identifier of the target managed process."),
                "input": prop("string", "UTF-8 input payload to write to standard input."),
                "session_id": sessionProp,
                "approval_ticket": ticketProp
            ],
            required: ["proc_session_id", "input"], readOnly: false, destructive: true, idempotent: false
        ),
        makeTool(
            name: CommanderToolNames.procStatus,
            description: "Poll execution state and output chunks from a managed process starting at cursor_offset. Pass wait_ms to wait for new output or exit instead of polling.",
            properties: [
                "proc_session_id": prop("string", "Identifier of the target managed process."),
                "cursor_offset": prop("integer", "Byte offset cursor into the process output buffer.", minimum: 0),
                "wait_ms": prop("integer", "Wait up to this many milliseconds for output past cursor_offset or process exit (0 returns at once).", minimum: 0, maximum: 10000),
                "session_id": sessionProp
            ],
            required: ["proc_session_id"], readOnly: true, destructive: false, idempotent: true
        ),
        makeTool(
            name: CommanderToolNames.procList,
            description: "List active and completed managed processes scoped to the session.",
            properties: ["session_id": sessionProp],
            readOnly: true, destructive: false, idempotent: true
        ),
        makeTool(
            name: CommanderToolNames.procKill,
            description: "Terminate a managed process group belonging to the session.",
            properties: [
                "proc_session_id": prop("string", "Identifier of the managed process to terminate."),
                "session_id": sessionProp
            ],
            required: ["proc_session_id"], readOnly: false, destructive: true, idempotent: true
        ),
        makeTool(
            name: CommanderToolNames.desktopScreenshot,
            description: "Capture a downscaled PNG screenshot of a specific window or ticket-approved display.",
            properties: [
                "scope": prop("string", "Capture scope ('window' or 'display').", enumValues: ["window", "display"]),
                "window_id": prop("string", "Target window identifier required when scope is 'window'."),
                "display_id": prop("integer", "Target display identifier when scope is 'display'.", minimum: 0),
                "max_edge": prop("integer", "Maximum longest-edge pixel size (64..1920).", minimum: 64, maximum: 1920),
                "session_id": sessionProp,
                "approval_ticket": ticketProp
            ],
            readOnly: true, destructive: false, idempotent: true
        ),
        makeTool(
            name: CommanderToolNames.desktopClipboardRead,
            description: "Read plain text from the general clipboard after ticket approval and concealed-data checks.",
            properties: [
                "nonce": prop("string", "Optional caller nonce bound to the single-use approval ticket."),
                "session_id": sessionProp,
                "approval_ticket": ticketProp
            ],
            readOnly: true, destructive: false, idempotent: false
        ),
        makeTool(
            name: CommanderToolNames.desktopClipboardWrite,
            description: "Write UTF-8 plain text to the general clipboard after ticket approval.",
            properties: [
                "text": prop("string", "Plain text content to place on the general clipboard."),
                "session_id": sessionProp,
                "approval_ticket": ticketProp
            ],
            required: ["text"], readOnly: false, destructive: true, idempotent: true
        )
    ]

    public static let memoryTools: [MCPTool] = [
        makeTool(
            name: CommanderMemoryToolNames.memoryList,
            description: "List non-authoritative workspace setup notes (e.g. test command, Python path) scoped to an allowed folder.",
            properties: [
                "workspace": prop("string", "Optional allowed workspace directory path (defaults to primary allowed root)."),
                "tag": prop("string", "Optional tag filter."),
                "session_id": sessionProp
            ],
            readOnly: true, destructive: false, idempotent: true
        ),
        makeTool(
            name: CommanderMemoryToolNames.memoryUpsert,
            description: "Save a benign, non-authoritative workspace setup note. Rejects credentials, keys, tokens, and secrets under KEY-1.",
            properties: [
                "key": prop("string", "Benign preference key name (e.g. 'python_path', 'test_cmd')."),
                "value": prop("string", "Non-secret note value (<= 2048 bytes)."),
                "tags": MCPToolProperty(type: "array", description: "Optional classification tags."),
                "workspace": prop("string", "Optional allowed workspace directory path (defaults to primary allowed root)."),
                "session_id": sessionProp
            ],
            required: ["key", "value"], readOnly: false, destructive: false, idempotent: true
        ),
        makeTool(
            name: CommanderMemoryToolNames.memoryDelete,
            description: "Delete a non-authoritative workspace setup note by key.",
            properties: [
                "key": prop("string", "Memory note key to remove."),
                "workspace": prop("string", "Optional allowed workspace directory path (defaults to primary allowed root)."),
                "session_id": sessionProp
            ],
            required: ["key"], readOnly: false, destructive: true, idempotent: true
        )
    ]

    private static func prop(
        _ type: String, _ description: String,
        minimum: Int? = nil, maximum: Int? = nil, enumValues: [String]? = nil
    ) -> MCPToolProperty {
        MCPToolProperty(type: type, description: description, minimum: minimum, maximum: maximum, enum: enumValues)
    }

    private static func makeTool(
        name: String, description: String, properties: [String: MCPToolProperty],
        required: [String]? = nil, readOnly: Bool, destructive: Bool, idempotent: Bool, openWorld: Bool = false
    ) -> MCPTool {
        MCPTool(
            name: name, description: description,
            inputSchema: MCPToolInputSchema(type: "object", properties: properties, required: required, additionalProperties: false),
            readOnlyHint: readOnly, destructiveHint: destructive, idempotentHint: idempotent, openWorldHint: openWorld
        )
    }
}
