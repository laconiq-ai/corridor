import Foundation

// MARK: - Element Root Kind & Locator

public enum ElementRootKind: String, Codable, Equatable, Sendable, Hashable {
    case application
    case window
}

public struct ElementLocator: Codable, Equatable, Sendable, Hashable {
    public let refId: String
    public let targetPid: Int32
    public let bundleId: String?
    public let processStartTime: Double
    public let windowId: String?
    public let rootKind: ElementRootKind
    public let pathIndices: [Int]
    public let role: String
    public let subrole: String?
    public let identifier: String?
    public let titleHash: String?
    public let isSecure: Bool
    public let createdAt: Double
    public let expiresAt: Double

    public init(
        refId: String,
        targetPid: Int32,
        bundleId: String? = nil,
        processStartTime: Double = 0.0,
        windowId: String? = nil,
        rootKind: ElementRootKind? = nil,
        pathIndices: [Int] = [],
        role: String,
        subrole: String? = nil,
        identifier: String? = nil,
        titleHash: String? = nil,
        isSecure: Bool = false,
        createdAt: Double = Date().timeIntervalSince1970,
        expiresAt: Double = Date().timeIntervalSince1970 + CorridorIdentity.expiryWindow
    ) {
        self.refId = refId
        self.targetPid = targetPid
        self.bundleId = bundleId
        self.processStartTime = processStartTime
        self.windowId = windowId
        self.rootKind = rootKind ?? (windowId != nil ? .window : .application)
        self.pathIndices = pathIndices
        self.role = role
        self.subrole = subrole
        self.identifier = identifier
        self.titleHash = titleHash
        self.isSecure = isSecure
        self.createdAt = createdAt
        self.expiresAt = expiresAt
    }

    enum CodingKeys: String, CodingKey {
        case refId
        case targetPid
        case bundleId
        case processStartTime
        case windowId
        case rootKind
        case pathIndices
        case role
        case subrole
        case identifier
        case titleHash
        case isSecure
        case createdAt
        case expiresAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.refId = try container.decode(String.self, forKey: .refId)
        self.targetPid = try container.decode(Int32.self, forKey: .targetPid)
        self.bundleId = try container.decodeIfPresent(String.self, forKey: .bundleId)
        self.processStartTime = try container.decodeIfPresent(Double.self, forKey: .processStartTime) ?? 0.0
        self.windowId = try container.decodeIfPresent(String.self, forKey: .windowId)
        let decodedRoot = try container.decodeIfPresent(ElementRootKind.self, forKey: .rootKind)
        self.rootKind = decodedRoot ?? (self.windowId != nil ? .window : .application)
        self.pathIndices = try container.decodeIfPresent([Int].self, forKey: .pathIndices) ?? []
        self.role = try container.decode(String.self, forKey: .role)
        self.subrole = try container.decodeIfPresent(String.self, forKey: .subrole)
        self.identifier = try container.decodeIfPresent(String.self, forKey: .identifier)
        self.titleHash = try container.decodeIfPresent(String.self, forKey: .titleHash)
        self.isSecure = try container.decodeIfPresent(Bool.self, forKey: .isSecure) ?? false
        self.createdAt = try container.decodeIfPresent(Double.self, forKey: .createdAt) ?? Date().timeIntervalSince1970
        self.expiresAt = try container.decodeIfPresent(Double.self, forKey: .expiresAt) ?? (Date().timeIntervalSince1970 + CorridorIdentity.expiryWindow)
    }

    /// Canonical delimited string for SHA-256 target digest generation.
    public var canonicalTargetString: String {
        let pathStr = pathIndices.map(String.init).joined(separator: "/")
        return "\(bundleId ?? "")|\(windowId ?? "")|\(pathStr)|\(role)|\(subrole ?? "")|\(identifier ?? "")|\(titleHash ?? "")"
    }

    public var isExpired: Bool {
        Date().timeIntervalSince1970 > expiresAt
    }

    /// Returns a copy whose expiry is `expiresAt`. The target digest ignores this field.
    public func withExpiresAt(_ expiresAt: Double) -> ElementLocator {
        ElementLocator(
            refId: refId,
            targetPid: targetPid,
            bundleId: bundleId,
            processStartTime: processStartTime,
            windowId: windowId,
            rootKind: rootKind,
            pathIndices: pathIndices,
            role: role,
            subrole: subrole,
            identifier: identifier,
            titleHash: titleHash,
            isSecure: isSecure,
            createdAt: createdAt,
            expiresAt: expiresAt
        )
    }
}

// MARK: - Driver Permission Status

public struct DriverPermissionStatus: Codable, Equatable, Sendable {
    public enum State: String, Codable, Equatable, Sendable {
        case granted
        case denied
        case notDetermined = "not_determined"
        case unsupported
    }

    public let state: State
    public let isGranted: Bool
    public let canPrompt: Bool
    public let platform: String
    public let osVersion: String
    public let architecture: String
    public let guidance: String?

    public var statusDescription: String {
        guidance ?? "Accessibility permission \(state.rawValue)"
    }

    public init(
        state: State,
        isGranted: Bool,
        canPrompt: Bool = false,
        platform: String,
        osVersion: String,
        architecture: String,
        guidance: String? = nil
    ) {
        self.state = state
        self.isGranted = isGranted
        self.canPrompt = canPrompt
        self.platform = platform
        self.osVersion = osVersion
        self.architecture = architecture
        self.guidance = guidance
    }

    public init(
        isGranted: Bool,
        canPrompt: Bool = false,
        statusDescription: String,
        platform: String = "unknown",
        osVersion: String = "unknown",
        architecture: String = "unknown"
    ) {
        self.state = isGranted ? .granted : .denied
        self.isGranted = isGranted
        self.canPrompt = canPrompt
        self.guidance = statusDescription
        self.platform = platform
        self.osVersion = osVersion
        self.architecture = architecture
    }
}

// MARK: - Action Outcomes & Execution Result

public enum ActionOutcomeStatus: String, Codable, Equatable, Sendable {
    case confirmed      // OS confirmed action success
    case acknowledged   // Dispatched, completion cannot be proven
    case attempted      // Dispatched, state unknown
    case noEffect       // Dispatched without observable change
    case failed         // Explicit failure
}

public struct ActionExecutionResult: Codable, Equatable, Sendable {
    public let outcome: ActionOutcomeStatus
    public let action: String
    public let targetRefId: String?
    public let message: String
    public let isRetryable: Bool
    public let sideEffectState: String
    public let durationMs: Double
    public let metadata: [String: String]

    public var status: ActionOutcomeStatus { outcome }
    public var refId: String? { targetRefId }

    public init(
        outcome: ActionOutcomeStatus,
        action: String,
        targetRefId: String? = nil,
        message: String,
        isRetryable: Bool = false,
        sideEffectState: String = "confirmed",
        durationMs: Double = 0.0,
        metadata: [String: String] = [:]
    ) {
        self.outcome = outcome
        self.action = action
        self.targetRefId = targetRefId
        self.message = message
        self.isRetryable = isRetryable
        self.sideEffectState = sideEffectState
        self.durationMs = durationMs
        self.metadata = metadata
    }

    public init(
        status: ActionOutcomeStatus,
        action: String,
        refId: String? = nil,
        message: String = "",
        isRetryable: Bool = false,
        sideEffectState: String = "confirmed",
        durationMs: Double = 0.0,
        metadata: [String: String] = [:]
    ) {
        self.init(
            outcome: status,
            action: action,
            targetRefId: refId,
            message: message.isEmpty ? "Action '\(action)' executed with status \(status.rawValue)." : message,
            isRetryable: isRetryable,
            sideEffectState: sideEffectState,
            durationMs: durationMs,
            metadata: metadata
        )
    }
}

// MARK: - Verification Outcome

public struct VerificationOutcome: Codable, Equatable, Sendable {
    public enum Status: String, Codable, Equatable, Sendable {
        case verified
        case valid
        case targetNotFound = "target_not_found"
        case targetMutated = "target_mutated"
        case targetChanged = "target_changed"
        case targetMoved = "target_moved"
        case processRecycled = "process_recycled"
        case processExited = "process_exited"
        case windowClosed = "window_closed"
        case appTerminated = "app_terminated"
    }

    public let status: Status
    public let isVerified: Bool
    public let refId: String
    public let reason: String
    public let liveTargetDigest: String?
    public let expectedTargetDigest: String?

    public init(
        status: Status,
        refId: String,
        reason: String,
        liveTargetDigest: String? = nil,
        expectedTargetDigest: String? = nil
    ) {
        self.status = status
        self.isVerified = (status == .verified || status == .valid)
        self.refId = refId
        self.reason = reason
        self.liveTargetDigest = liveTargetDigest
        self.expectedTargetDigest = expectedTargetDigest
    }

    public static func match(refId: String, digest: String) -> VerificationOutcome {
        VerificationOutcome(
            status: .verified,
            refId: refId,
            reason: "Target verified successfully matching locator digest.",
            liveTargetDigest: digest,
            expectedTargetDigest: digest
        )
    }

    public static func valid(refId: String, digest: String? = nil) -> VerificationOutcome {
        VerificationOutcome(
            status: .valid,
            refId: refId,
            reason: "Target verified successfully.",
            liveTargetDigest: digest,
            expectedTargetDigest: digest
        )
    }

    public static func mismatch(
        status: Status,
        refId: String,
        reason: String,
        liveDigest: String? = nil,
        expectedDigest: String? = nil
    ) -> VerificationOutcome {
        VerificationOutcome(
            status: status,
            refId: refId,
            reason: reason,
            liveTargetDigest: liveDigest,
            expectedTargetDigest: expectedDigest
        )
    }
}
