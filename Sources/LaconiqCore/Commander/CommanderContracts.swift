import Foundation

// MARK: - Phase 4 (`LaconiqCommander`) Error Catalog

public enum CommanderErrorCode: String, Codable, Equatable, Sendable {
    case invalidAllowRoot = "ERR_INVALID_ALLOW_ROOT"
    case profileToolDisabled = "ERR_PROFILE_TOOL_DISABLED"
    case screenshotSensitiveWindow = "ERR_SCREENSHOT_SENSITIVE_WINDOW"
    case screenRecordingDenied = "ERR_SCREEN_RECORDING_DENIED"
    case fsOutsideAllowRoot = "ERR_FS_OUTSIDE_ALLOW_ROOT"
    case fsSpecialOrHardlinkDenied = "ERR_FS_SPECIAL_OR_HARDLINK_DENIED"
    case fsSecretDenylist = "ERR_FS_SECRET_DENYLIST"
    case procCommandDenylist = "ERR_PROC_COMMAND_DENYLIST"
    case approvalRequired = "ERR_APPROVAL_REQUIRED"
    case fsSha256Mismatch = "ERR_FS_SHA256_MISMATCH"
    case clipboardConcealedData = "ERR_CLIPBOARD_CONCEALED_DATA"
    case procLimitExceeded = "ERR_PROC_LIMIT_EXCEEDED"
    case resourceCapExceeded = "ERR_RESOURCE_CAP_EXCEEDED"
    case platformUnsupported = "ERR_PLATFORM_UNSUPPORTED"
}

public struct CommanderError: Error, LocalizedError, Equatable, Codable, Sendable {
    public let code: CommanderErrorCode
    public let httpStatus: Int
    public let jsonRpcCode: Int
    public let cliExitCode: Int32
    public let reason: String

    public init(
        code: CommanderErrorCode,
        httpStatus: Int,
        jsonRpcCode: Int,
        cliExitCode: Int32,
        reason: String
    ) {
        self.code = code
        self.httpStatus = httpStatus
        self.jsonRpcCode = jsonRpcCode
        self.cliExitCode = cliExitCode
        self.reason = reason
    }

    public var errorDescription: String? { reason }

    public static func invalidAllowRoot(_ detail: String? = nil) -> CommanderError {
        CommanderError(
            code: .invalidAllowRoot, httpStatus: 400, jsonRpcCode: -32000, cliExitCode: 78,
            reason: detail ?? "Commander profile requires >=1 canonical --allow-root directory excluding system and unscoped home roots."
        )
    }

    public static func profileToolDisabled(_ tool: String) -> CommanderError {
        CommanderError(
            code: .profileToolDisabled, httpStatus: 403, jsonRpcCode: -32601, cliExitCode: 69,
            reason: "Tool '\(tool)' is not enabled in the active capability profile."
        )
    }

    public static func screenshotSensitiveWindow(_ detail: String? = nil) -> CommanderError {
        CommanderError(
            code: .screenshotSensitiveWindow, httpStatus: 403, jsonRpcCode: -32011, cliExitCode: 77,
            reason: detail ?? "Capture refused: target or active input context involves a protected credential window."
        )
    }

    public static func screenRecordingDenied() -> CommanderError {
        CommanderError(
            code: .screenRecordingDenied, httpStatus: 403, jsonRpcCode: -32012, cliExitCode: 77,
            reason: "macOS Screen Recording permission is not granted for \(CorridorIdentity.displayName)."
        )
    }

    public static func fsOutsideAllowRoot(_ detail: String? = nil) -> CommanderError {
        CommanderError(
            code: .fsOutsideAllowRoot, httpStatus: 403, jsonRpcCode: -32020, cliExitCode: 77,
            reason: detail ?? "Resolved path escapes configured --allow-root jail or traverses a forbidden symlink."
        )
    }

    public static func fsSpecialOrHardlinkDenied(_ detail: String? = nil) -> CommanderError {
        CommanderError(
            code: .fsSpecialOrHardlinkDenied, httpStatus: 403, jsonRpcCode: -32021, cliExitCode: 77,
            reason: detail ?? "Refusing operation on special file node or multi-linked file outside jail proof."
        )
    }

    public static func fsSecretDenylist(_ detail: String? = nil) -> CommanderError {
        CommanderError(
            code: .fsSecretDenylist, httpStatus: 403, jsonRpcCode: -32022, cliExitCode: 77,
            reason: detail ?? "Operation refused: path matches mandatory credential and secret-file denylist."
        )
    }

    public static func procCommandDenylist(_ detail: String? = nil) -> CommanderError {
        CommanderError(
            code: .procCommandDenylist, httpStatus: 403, jsonRpcCode: -32023, cliExitCode: 77,
            reason: detail ?? "Execution refused: executable or subcommand matches mandatory privilege/credential denylist."
        )
    }

    public static func approvalRequired(_ detail: String? = nil) -> CommanderError {
        CommanderError(
            code: .approvalRequired, httpStatus: 403, jsonRpcCode: -32030, cliExitCode: 5,
            reason: detail ?? "Human approval ticket required for mutating or sensitive operation."
        )
    }

    public static func fsSha256Mismatch(_ detail: String? = nil) -> CommanderError {
        CommanderError(
            code: .fsSha256Mismatch, httpStatus: 409, jsonRpcCode: -32040, cliExitCode: 65,
            reason: detail ?? "File content SHA-256 changed since read; refresh file before fs_edit."
        )
    }

    public static func clipboardConcealedData(_ detail: String? = nil) -> CommanderError {
        CommanderError(
            code: .clipboardConcealedData, httpStatus: 403, jsonRpcCode: -32041, cliExitCode: 77,
            reason: detail ?? "Clipboard read refused: pasteboard contains concealed or transient credential data."
        )
    }

    public static func procLimitExceeded(_ detail: String? = nil) -> CommanderError {
        CommanderError(
            code: .procLimitExceeded, httpStatus: 429, jsonRpcCode: -32042, cliExitCode: 75,
            reason: detail ?? "Maximum concurrent managed process limit (8) reached."
        )
    }

    public static func resourceCapExceeded(_ detail: String) -> CommanderError {
        CommanderError(
            code: .resourceCapExceeded, httpStatus: 413, jsonRpcCode: -32043, cliExitCode: 65,
            reason: detail
        )
    }

    public static func platformUnsupported(_ capability: String) -> CommanderError {
        CommanderError(
            code: .platformUnsupported, httpStatus: 501, jsonRpcCode: -32050, cliExitCode: 69,
            reason: "Capability '\(capability)' is not yet implemented on this host operating system."
        )
    }
}

// MARK: - Canonical 14 Commander Tool Names & Profile Config

public enum CommanderToolNames {
    public static let fsRead = "fs_read"
    public static let fsStat = "fs_stat"
    public static let fsList = "fs_list"
    public static let fsSearch = "fs_search"
    public static let fsWrite = "fs_write"
    public static let fsEdit = "fs_edit"
    public static let procStart = "proc_start"
    public static let procStdin = "proc_stdin"
    public static let procStatus = "proc_status"
    public static let procList = "proc_list"
    public static let procKill = "proc_kill"
    public static let desktopScreenshot = "desktop_screenshot"
    public static let desktopClipboardRead = "desktop_clipboard_read"
    public static let desktopClipboardWrite = "desktop_clipboard_write"

    public static let all: [String] = [
        fsRead, fsStat, fsList, fsSearch, fsWrite, fsEdit,
        procStart, procStdin, procStatus, procList, procKill,
        desktopScreenshot, desktopClipboardRead, desktopClipboardWrite
    ]

    public static let allSet: Set<String> = Set(all)
}

public enum CommanderMemoryToolNames {
    public static let memoryList = "corridor_memory_list"
    public static let memoryUpsert = "corridor_memory_upsert"
    public static let memoryDelete = "corridor_memory_delete"

    public static let all: [String] = [memoryList, memoryUpsert, memoryDelete]
    public static let allSet: Set<String> = Set(all)
}

public enum ProcessSandboxMode: String, Codable, Equatable, Sendable {
    case disabled
    case auto
    case strict
}

public struct CommanderProfileConfig: Codable, Equatable, Sendable {
    public let allowRoots: [String]
    public let autoApproveScopedWrites: Bool
    public let autoApproveScopedProc: Bool
    public let allowedTools: Set<String>?
    public let maxConcurrentProcesses: Int
    public let defaultSessionId: String
    public let allowClipboard: Bool
    public let allowScreenshots: Bool
    public let allowProcessExecution: Bool
    public let processSandboxMode: ProcessSandboxMode
    public let enableWorkspaceMemory: Bool
    public let usePermissionGrants: Bool

    public init(
        allowRoots: [String],
        autoApproveScopedWrites: Bool = false,
        autoApproveScopedProc: Bool = false,
        allowedTools: Set<String>? = nil,
        maxConcurrentProcesses: Int = 8,
        defaultSessionId: String = "default",
        allowClipboard: Bool = true,
        allowScreenshots: Bool = true,
        allowProcessExecution: Bool = true,
        processSandboxMode: ProcessSandboxMode = .auto,
        enableWorkspaceMemory: Bool = false,
        usePermissionGrants: Bool = false
    ) {
        self.allowRoots = allowRoots
        self.autoApproveScopedWrites = autoApproveScopedWrites
        self.autoApproveScopedProc = autoApproveScopedProc
        self.allowedTools = allowedTools
        self.maxConcurrentProcesses = max(1, maxConcurrentProcesses)
        self.defaultSessionId = defaultSessionId
        self.allowClipboard = allowClipboard
        self.allowScreenshots = allowScreenshots
        self.allowProcessExecution = allowProcessExecution
        self.processSandboxMode = processSandboxMode
        self.enableWorkspaceMemory = enableWorkspaceMemory
        self.usePermissionGrants = usePermissionGrants
    }

    public static func computeAllowRootsDigest(_ canonicalRoots: [String]) -> String {
        DigestEngine.sha256(canonicalRoots.sorted().joined(separator: "\n"))
    }
}

// MARK: - Screen & Clipboard Driver Seam

public enum ScreenshotScope: String, Codable, Equatable, Sendable {
    case window
    case display
}

public struct ScreenshotCaptureRequest: Codable, Equatable, Sendable {
    public let scope: ScreenshotScope
    public let windowId: String?
    public let displayId: UInt32?
    public let maxEdge: Int

    public init(
        scope: ScreenshotScope = .window,
        windowId: String? = nil,
        displayId: UInt32? = nil,
        maxEdge: Int = 1920
    ) {
        self.scope = scope
        self.windowId = windowId
        self.displayId = displayId
        self.maxEdge = min(1920, max(64, maxEdge))
    }
}

public struct ScreenshotArtifact: Codable, Equatable, Sendable {
    public let pngBase64: String
    public let width: Int
    public let height: Int
    public let byteCount: Int
    public let sha256: String
    public let scope: ScreenshotScope
    public let targetId: String

    public init(
        pngBase64: String,
        width: Int,
        height: Int,
        byteCount: Int,
        sha256: String,
        scope: ScreenshotScope,
        targetId: String
    ) {
        self.pngBase64 = pngBase64
        self.width = width
        self.height = height
        self.byteCount = byteCount
        self.sha256 = sha256
        self.scope = scope
        self.targetId = targetId
    }
}

public protocol CommanderDriverProtocol: Sendable {
    func isScreenRecordingAuthorized() -> Bool
    func isSecureEventInputActive() -> Bool
    func captureScreenshot(request: ScreenshotCaptureRequest) throws -> ScreenshotArtifact
    func readClipboardPlainText() throws -> String
    func writeClipboardPlainText(_ text: String) throws
}

// MARK: - MCP Extension Tool Pack Seam & Dual-Digest Ticket Gate

public protocol MCPExtensionToolPack: Sendable {
    var tools: [MCPTool] { get }
    func handlesTool(_ toolName: String) -> Bool
    func dispatchTool(toolName: String, args: [String: Any]) throws -> [String: Any]
}

public enum CommanderTicketGate {
    public enum GateDecision: Equatable, Sendable {
        case pendingTicket(ApprovalTicket)
        case consumed(ApprovalTicket)
    }

    public static func evaluateOrCreateTicket(
        store: ApprovalStoreProtocol,
        action: String,
        targetKey: String,
        role: String,
        arguments: [String: String],
        metadata: [String: String] = [:],
        sessionId: String = "default",
        providedTicketId: String?
    ) throws -> GateDecision {
        let locator = ElementLocator(
            refId: "@commander:\(action)",
            targetPid: 0,
            bundleId: "com.laconiq.commander",
            processStartTime: 0.0,
            windowId: nil,
            pathIndices: [],
            role: role,
            identifier: targetKey,
            titleHash: DigestEngine.sha256(targetKey)
        )

        let trimmedTicket = providedTicketId?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let ticketId = trimmedTicket, !ticketId.isEmpty else {
            let created = try store.createTicket(
                action: action,
                locator: locator,
                arguments: arguments,
                metadata: metadata,
                sessionId: sessionId,
                callerId: nil,
                spaceId: nil
            )
            return .pendingTicket(created)
        }

        guard let existing = try store.getTicket(ticketId: ticketId) else {
            throw ServiceError.ticketNotFound(ticketId: ticketId)
        }
        if existing.action != action {
            throw ServiceError.actionMismatch(ticketId: ticketId, expected: action, actual: existing.action)
        }
        if existing.sessionId != sessionId {
            throw ServiceError.sessionScopeMismatch(ticketId: ticketId, expectedSession: existing.sessionId, actualSession: sessionId)
        }
        let expectedTargetDigest = ApprovalTicket.computeTargetDigest(locator: locator)
        if !existing.targetDigest.isEmpty && existing.targetDigest != expectedTargetDigest {
            throw ServiceError.tamperedTargetDigest(ticketId: ticketId, expected: existing.targetDigest, actual: expectedTargetDigest)
        }
        let expectedArgsDigest = ApprovalTicket.computeArgumentsDigest(arguments)
        if !existing.argumentsDigest.isEmpty && existing.argumentsDigest != expectedArgsDigest {
            throw ServiceError.tamperedArgumentsDigest(ticketId: ticketId, expected: existing.argumentsDigest, actual: expectedArgsDigest)
        }

        do {
            let consumed = try store.consumeTicket(ticketId: ticketId)
            return .consumed(consumed)
        } catch let err as ApprovalError {
            throw ServiceError.from(approvalError: err)
        }
    }

    public static func approvalRequiredPayload(ticket: ApprovalTicket) -> [String: Any] {
        [
            "ok": false,
            "status": "approval_required",
            "error_code": CommanderErrorCode.approvalRequired.rawValue,
            "ticket_id": ticket.ticketId,
            "action": ticket.action,
            "target_digest": ticket.targetDigest,
            "arguments_digest": ticket.argumentsDigest,
            "expires_at": ticket.expiresAt,
            "message": "Approval ticket '\(ticket.ticketId)' is required before running '\(ticket.action)'."
        ]
    }
}

extension ServiceError {
    public static func invalidArgument(argument: String, reason: String) -> ServiceError {
        .invalidParameter(parameter: argument, reason: reason)
    }
}
