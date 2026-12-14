import Foundation

// MARK: - Capability Profiles

public enum CapabilityProfile: String, Codable, Equatable, Sendable {
    case accessibility
    case commander
}

// MARK: - Interrupted Mutating Action Metadata

public enum InterruptedActionOutcome: String, Codable, Equatable, Sendable {
    case completed
    case unknown
}

public struct InterruptedMutationRecord: Codable, Equatable, Sendable {
    public let sessionId: String
    public let operatorKeyId: String
    public let toolName: String
    public let ticketId: String?
    public var outcome: InterruptedActionOutcome
    public let interruptedAt: Double

    enum CodingKeys: String, CodingKey {
        case sessionId = "session_id"
        case operatorKeyId = "operator_key_id"
        case toolName = "tool"
        case ticketId = "ticket_id"
        case outcome
        case interruptedAt = "interrupted_at"
    }

    public init(
        sessionId: String,
        operatorKeyId: String,
        toolName: String,
        ticketId: String? = nil,
        outcome: InterruptedActionOutcome,
        interruptedAt: Double = Date().timeIntervalSince1970
    ) {
        self.sessionId = sessionId
        self.operatorKeyId = operatorKeyId
        self.toolName = toolName
        self.ticketId = ticketId
        self.outcome = outcome
        self.interruptedAt = interruptedAt
    }

    public func toDictionary() -> [String: Any] {
        var dict: [String: Any] = [
            "session_id": sessionId,
            "operator_key_id": operatorKeyId,
            "tool": toolName,
            "outcome": outcome.rawValue,
            "interrupted_at": interruptedAt
        ]
        if let ticketId, !ticketId.isEmpty {
            dict["ticket_id"] = ticketId
        }
        return dict
    }
}

// MARK: - Error Catalog & Refusal Precedence
// `RemoteError` keeps its historical name; in this local build it carries refusals such as
// a self-target or a disabled profile tool.

public enum RemoteErrorCode: String, Codable, Equatable, Sendable {
    case plaintextNonLoopback = "ERR_PLAINTEXT_NON_LOOPBACK"
    case insecureWsEndpoint = "ERR_INSECURE_WS_ENDPOINT"
    case invalidAllowRoot = "ERR_INVALID_ALLOW_ROOT"
    case hostRebindBlocked = "ERR_HOST_REBIND_BLOCKED"
    case originForbidden = "ERR_ORIGIN_FORBIDDEN"
    case authTokenInvalid = "ERR_AUTH_TOKEN_INVALID"
    case sessionNotFound = "ERR_SESSION_NOT_FOUND"
    case sessionLocked = "ERR_SESSION_LOCKED"
    case sessionPausedOnDisconnect = "ERR_SESSION_PAUSED_ON_DISCONNECT"
    case rateLimitExceeded = "ERR_RATE_LIMIT_EXCEEDED"
    case turnBudgetExhausted = "ERR_TURN_BUDGET_EXHAUSTED"
    case profileToolDisabled = "ERR_PROFILE_TOOL_DISABLED"
    case selfTargetForbidden = "ERR_SELF_TARGET_FORBIDDEN"
    case approvalRequired = "ERR_APPROVAL_REQUIRED"
    case signatureVerifyFailed = "ERR_SIGNATURE_VERIFY_FAILED"
    case platformUnsupported = "ERR_PLATFORM_UNSUPPORTED"
    case transportFailure = "ERR_REMOTE_TRANSPORT_FAILURE"
}

public struct RemoteError: Error, LocalizedError, Equatable, Codable, Sendable {
    public let code: RemoteErrorCode
    public let httpStatus: Int
    public let jsonRpcCode: Int
    public let cliExitCode: Int32
    public let reason: String
    public let interruptedMutation: InterruptedMutationRecord?

    public init(
        code: RemoteErrorCode,
        httpStatus: Int,
        jsonRpcCode: Int,
        cliExitCode: Int32,
        reason: String,
        interruptedMutation: InterruptedMutationRecord? = nil
    ) {
        self.code = code
        self.httpStatus = httpStatus
        self.jsonRpcCode = jsonRpcCode
        self.cliExitCode = cliExitCode
        self.reason = reason
        self.interruptedMutation = interruptedMutation
    }

    public var errorDescription: String? { reason }

    public static func plaintextNonLoopback() -> RemoteError {
        RemoteError(
            code: .plaintextNonLoopback, httpStatus: 400, jsonRpcCode: -32000, cliExitCode: 78,
            reason: "Refusing non-loopback bind without --tls-cert and --tls-key (TLS 1.3 required)."
        )
    }

    public static func insecureWsEndpoint() -> RemoteError {
        RemoteError(
            code: .insecureWsEndpoint, httpStatus: 400, jsonRpcCode: -32000, cliExitCode: 78,
            reason: "Refusing plaintext ws:// endpoint; wss:// TLS 1.3 is required."
        )
    }

    public static func hostRebindBlocked() -> RemoteError {
        RemoteError(
            code: .hostRebindBlocked, httpStatus: 403, jsonRpcCode: -32001, cliExitCode: 77,
            reason: "Request Host header does not match permitted listener host allowlist."
        )
    }

    public static func originForbidden() -> RemoteError {
        RemoteError(
            code: .originForbidden, httpStatus: 403, jsonRpcCode: -32002, cliExitCode: 77,
            reason: "Cross-origin request blocked: Origin header is not in --allow-origin allowlist."
        )
    }

    public static func authTokenInvalid(_ detail: String? = nil) -> RemoteError {
        RemoteError(
            code: .authTokenInvalid, httpStatus: 401, jsonRpcCode: -32003, cliExitCode: 77,
            reason: detail ?? "Missing, expired, or invalid scoped bearer session token."
        )
    }

    public static func sessionNotFound(_ detail: String? = nil) -> RemoteError {
        RemoteError(
            code: .sessionNotFound, httpStatus: 404, jsonRpcCode: -32007, cliExitCode: 65,
            reason: detail ?? "Unknown or closed Mcp-Session-Id; initialize a fresh MCP session."
        )
    }

    public static func sessionLocked(_ detail: String? = nil) -> RemoteError {
        RemoteError(
            code: .sessionLocked, httpStatus: 409, jsonRpcCode: -32008, cliExitCode: 75,
            reason: detail ?? "Desktop session lock is currently held by another active operator."
        )
    }

    public static func sessionPausedOnDisconnect(_ record: InterruptedMutationRecord? = nil) -> RemoteError {
        let message: String
        if let rec = record {
            let ticketClause = (rec.ticketId?.isEmpty == false) ? " (ticket '\(rec.ticketId!)')" : ""
            switch rec.outcome {
            case .completed:
                message = "Remote session is paused after disconnect interrupted mutating tool '\(rec.toolName)'\(ticketClause). Recorded outcome: completed (local execution finished before response delivery; do not blindly replay). Inspect the desktop and run '\(CorridorIdentity.command) resume' to continue."
            case .unknown:
                message = "Remote session is paused after disconnect interrupted mutating tool '\(rec.toolName)'\(ticketClause). Recorded outcome: unknown (connection dropped before completion could be confirmed; verify desktop state before retrying). Run '\(CorridorIdentity.command) resume' to continue."
            }
        } else {
            message = "Remote session is paused after mid-turn disconnect; run '\(CorridorIdentity.command) resume' to continue."
        }
        return RemoteError(
            code: .sessionPausedOnDisconnect,
            httpStatus: 503,
            jsonRpcCode: -32004,
            cliExitCode: 75,
            reason: message,
            interruptedMutation: record
        )
    }

    public static func rateLimitExceeded(_ detail: String? = nil) -> RemoteError {
        RemoteError(
            code: .rateLimitExceeded, httpStatus: 429, jsonRpcCode: -32005, cliExitCode: 75,
            reason: detail ?? "Connection request rate or payload limit exceeded."
        )
    }

    public static func turnBudgetExhausted() -> RemoteError {
        RemoteError(
            code: .turnBudgetExhausted, httpStatus: 429, jsonRpcCode: -32006, cliExitCode: 75,
            reason: "Session turn budget exhausted; issue a new scoped session token to continue."
        )
    }

    public static func profileToolDisabled(_ tool: String) -> RemoteError {
        RemoteError(
            code: .profileToolDisabled, httpStatus: 403, jsonRpcCode: -32601, cliExitCode: 69,
            reason: "Tool '\(tool)' is not enabled in the active capability profile."
        )
    }

    public static func selfTargetForbidden() -> RemoteError {
        RemoteError(
            code: .selfTargetForbidden, httpStatus: 403, jsonRpcCode: -32010, cliExitCode: 77,
            reason: "Targeting com.laconiq.corridor or its approval HUD is forbidden."
        )
    }

    public static func signatureVerifyFailed(_ detail: String? = nil) -> RemoteError {
        RemoteError(
            code: .signatureVerifyFailed, httpStatus: 403, jsonRpcCode: -32031, cliExitCode: 77,
            reason: detail ?? "Signed operator approval failed Ed25519 verification, expiry check, or replay guard."
        )
    }

    public static func platformUnsupported(_ capability: String) -> RemoteError {
        RemoteError(
            code: .platformUnsupported, httpStatus: 501, jsonRpcCode: -32050, cliExitCode: 69,
            reason: "Capability '\(capability)' is not yet implemented on this host operating system."
        )
    }
}

public protocol ApprovalHUDPresenter: Sendable {
    func presentApprovalPrompt(
        ticket: ApprovalTicket,
        operatorLabel: String?,
        decisionHandler: @escaping @Sendable (_ approved: Bool, _ actor: String, _ reason: String?) -> Void
    )
    func dismissPrompt(ticketId: String)
}
