import Foundation

// MARK: - Desktop Service Configuration

public struct DesktopServiceConfiguration: Sendable, Equatable {
    /// If true, mutating operations (click, setValue, type, press, focus) require
    /// out-of-turn approval tickets rather than executing directly.
    public var requireApprovalForMutations: Bool

    /// Pilot guardrail: strictly disables physical keyboard injection when false.
    public var allowPhysicalKeyboard: Bool

    /// Enterprise desktop interaction mode (`background`, `handover`, or `isolated`).
    public var interactionMode: DesktopInteractionMode

    /// Optional allowlist of permitted target applications (name, bundleId, or PID string).
    /// Empty means all non-self applications are eligible.
    public var allowedApps: [String]

    /// Default persistent session identifier for reference storage.
    public var defaultSessionId: String

    /// Default TTL for approval tickets in seconds (default: 15 minutes / 900s).
    public var defaultApprovalTTL: TimeInterval

    /// Default TTL for reference store locators in seconds. Same 15-minute window as tickets.
    public var defaultReferenceTTL: TimeInterval

    /// How long one approval lasts: `session` (default) or strict `perAction`.
    public var approvalScope: ApprovalScope

    public static let `default` = DesktopServiceConfiguration(
        requireApprovalForMutations: false,
        allowPhysicalKeyboard: false,
        interactionMode: .background,
        allowedApps: [],
        defaultSessionId: "default",
        defaultApprovalTTL: CorridorIdentity.expiryWindow,
        defaultReferenceTTL: CorridorIdentity.expiryWindow
    )

    public static let agentPilot = DesktopServiceConfiguration(
        requireApprovalForMutations: true,
        allowPhysicalKeyboard: false,
        interactionMode: .background,
        allowedApps: [],
        defaultSessionId: "default",
        defaultApprovalTTL: CorridorIdentity.expiryWindow,
        defaultReferenceTTL: CorridorIdentity.expiryWindow
    )

    public init(
        requireApprovalForMutations: Bool = false,
        allowPhysicalKeyboard: Bool = false,
        interactionMode: DesktopInteractionMode = .isolated,
        allowedApps: [String] = [],
        defaultSessionId: String = "default",
        defaultApprovalTTL: TimeInterval = CorridorIdentity.expiryWindow,
        defaultReferenceTTL: TimeInterval = CorridorIdentity.expiryWindow,
        approvalScope: ApprovalScope = ApprovalScope.resolvedDefault()
    ) {
        self.requireApprovalForMutations = requireApprovalForMutations
        self.interactionMode = interactionMode
        self.allowPhysicalKeyboard = (interactionMode == .background) ? false : allowPhysicalKeyboard
        self.allowedApps = allowedApps
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        self.defaultSessionId = defaultSessionId
        self.defaultApprovalTTL = defaultApprovalTTL
        self.defaultReferenceTTL = defaultReferenceTTL
        self.approvalScope = approvalScope
    }
}

// MARK: - Service Action Result

public enum ServiceActionResult: Sendable, Equatable {
    /// Mutating action was verified and executed directly.
    case executed(ActionExecutionResult)

    /// Action requires out-of-turn approval; ticket created and persisted to disk.
    case approvalRequired(ApprovalTicket)
}

// MARK: - Service Error Taxonomy & CLI Exit Code Mapping

public enum ServiceError: Error, LocalizedError, Equatable, Sendable, Codable {
    // Exit Code 1: General execution failures & tamper detection
    case targetVerificationFailed(reason: String, status: String)
    case tamperedTargetDigest(ticketId: String, expected: String, actual: String)
    case tamperedArgumentsDigest(ticketId: String, expected: String, actual: String)
    case ticketAlreadyConsumed(ticketId: String, consumedAt: Double?)
    case ticketRejected(ticketId: String, reason: String?)
    case ticketInvalidated(ticketId: String, reason: String)
    case lockAcquisitionFailed(ticketId: String, errno: Int32)
    case actionExecutionFailed(action: String, reason: String)
    case storageIOError(reason: String)
    case serializationError(reason: String)
    case internalError(reason: String)
    case humanTakeoverActive(sessionId: String, reason: String)
    case handoverInterrupted(action: String, reason: String)
    case userInputActive(action: String, reason: String)

    // Exit Code 2: Invalid parameters & guardrails
    case actionMismatch(ticketId: String, expected: String, actual: String)
    case targetMismatch(ticketId: String, expectedRefId: String, actualRefId: String)
    case sessionScopeMismatch(ticketId: String, expectedSession: String, actualSession: String)
    case callerScopeMismatch(ticketId: String, expectedCaller: String, actualCaller: String)
    case spaceScopeMismatch(ticketId: String, expectedSpace: String, actualSpace: String)
    case auditRecordingFailed(reason: String, uncertainOutcome: Bool)
    case missingArgument(argument: String, usage: String)
    case invalidParameter(parameter: String, reason: String)
    case invalidSessionId(sessionId: String, reason: String)
    case invalidTicketId(ticketId: String, reason: String)
    case invalidKeyCombo(combo: String, reason: String)
    case destructiveShortcutBlocked(combo: String)
    case ambiguousApplication(query: String, candidates: [AppInfo])
    case pilotKeyboardDisabled(action: String, reason: String)
    case sharedInputRequiresHandover(action: String, reason: String)
    case isolatedSessionUnconfirmed(reason: String)
    case unsupportedOperation(operation: String, reason: String)
    case invalidStatusTransition(ticketId: String, from: String, to: String)

    // Exit Code 3: Target not found
    case applicationNotFound(query: String)
    case windowNotFound(windowId: String)
    case elementNotFound(refId: String)
    case sessionNotFound(sessionId: String)
    case sessionExpired(sessionId: String, expiredAt: Double)
    case locatorExpired(refId: String, expiredAt: Double)
    case ticketNotFound(ticketId: String)

    // Exit Code 4: Permissions & Scope
    case permissionDenied(reason: String)
    case storagePermissionDenied(path: String, reason: String)
    case insecureStorage(reason: String)
    case appOutOfScope(app: String, allowedApps: [String])

    // Exit Code 5: Approval & Consent required
    case approvalRequired(ticket: ApprovalTicket)
    case handoverConsentRequired(action: String, app: String, reason: String)
    case ticketNotApproved(ticketId: String, currentStatus: String)
    case ticketExpired(ticketId: String, expiresAt: Double)

    public var exitCode: Int32 {
        switch self {
        case .tamperedTargetDigest,
             .tamperedArgumentsDigest,
             .ticketAlreadyConsumed,
             .ticketRejected,
             .ticketInvalidated,
             .lockAcquisitionFailed,
             .actionExecutionFailed,
             .storageIOError,
             .serializationError,
             .internalError,
             .destructiveShortcutBlocked,
             .pilotKeyboardDisabled,
             .auditRecordingFailed,
             .humanTakeoverActive,
             .handoverInterrupted,
             .userInputActive:
            return 1

        case .missingArgument,
             .invalidParameter,
             .invalidSessionId,
             .invalidTicketId,
             .invalidKeyCombo,
             .ambiguousApplication,
             .sharedInputRequiresHandover,
             .isolatedSessionUnconfirmed,
             .unsupportedOperation,
             .invalidStatusTransition,
             .actionMismatch,
             .targetMismatch,
             .sessionScopeMismatch,
             .callerScopeMismatch,
             .spaceScopeMismatch:
            return 2

        case .targetVerificationFailed,
             .applicationNotFound,
             .windowNotFound,
             .elementNotFound,
             .sessionNotFound,
             .sessionExpired,
             .locatorExpired,
             .ticketNotFound:
            return 3

        case .permissionDenied,
             .storagePermissionDenied,
             .insecureStorage,
             .appOutOfScope:
            return 4

        case .approvalRequired,
             .handoverConsentRequired,
             .ticketNotApproved,
             .ticketExpired:
            return 5
        }
    }

    public var code: String {
        switch self {
        case .targetVerificationFailed: return "TARGET_VERIFICATION_FAILED"
        case .tamperedTargetDigest: return "TAMPERED_TARGET_DIGEST"
        case .tamperedArgumentsDigest: return "TAMPERED_ARGUMENTS_DIGEST"
        case .ticketAlreadyConsumed: return "TICKET_ALREADY_CONSUMED"
        case .ticketRejected: return "TICKET_REJECTED"
        case .ticketInvalidated: return "TICKET_INVALIDATED"
        case .lockAcquisitionFailed: return "LOCK_ACQUISITION_FAILED"
        case .actionExecutionFailed: return "ACTION_FAILED"
        case .storageIOError: return "STORAGE_IO_ERROR"
        case .serializationError: return "SERIALIZATION_ERROR"
        case .internalError: return "INTERNAL_ERROR"
        case .humanTakeoverActive: return "HUMAN_TAKEOVER_ACTIVE"
        case .handoverInterrupted: return "HANDOVER_INTERRUPTED"
        case .userInputActive: return "USER_INPUT_ACTIVE"

        case .missingArgument: return "MISSING_ARGUMENT"
        case .invalidParameter: return "INVALID_PARAMETER"
        case .invalidSessionId: return "INVALID_SESSION_ID"
        case .invalidTicketId: return "INVALID_TICKET_ID"
        case .invalidKeyCombo: return "INVALID_KEY_COMBO"
        case .destructiveShortcutBlocked: return "DESTRUCTIVE_SHORTCUT_BLOCKED"
        case .ambiguousApplication: return "AMBIGUOUS_APP_NAME"
        case .pilotKeyboardDisabled: return "PILOT_KEYBOARD_DISABLED"
        case .sharedInputRequiresHandover: return "SHARED_INPUT_REQUIRES_HANDOVER"
        case .isolatedSessionUnconfirmed: return "ISOLATED_SESSION_UNCONFIRMED"
        case .unsupportedOperation: return "UNSUPPORTED_OPERATION"
        case .invalidStatusTransition: return "INVALID_STATUS_TRANSITION"
        case .actionMismatch: return "ACTION_MISMATCH"
        case .targetMismatch: return "TARGET_MISMATCH"
        case .sessionScopeMismatch: return "SESSION_SCOPE_MISMATCH"
        case .callerScopeMismatch: return "CALLER_SCOPE_MISMATCH"
        case .spaceScopeMismatch: return "SPACE_SCOPE_MISMATCH"
        case .auditRecordingFailed: return "AUDIT_RECORDING_FAILED"

        case .applicationNotFound: return "APP_NOT_FOUND"
        case .windowNotFound: return "WINDOW_NOT_FOUND"
        case .elementNotFound: return "ELEMENT_NOT_FOUND"
        case .sessionNotFound: return "SESSION_NOT_FOUND"
        case .sessionExpired: return "SESSION_EXPIRED"
        case .locatorExpired: return "LOCATOR_EXPIRED"
        case .ticketNotFound: return "TICKET_NOT_FOUND"

        case .permissionDenied: return "PERMISSION_DENIED"
        case .storagePermissionDenied: return "STORAGE_PERMISSION_DENIED"
        case .insecureStorage: return "INSECURE_STORAGE"
        case .appOutOfScope: return "APP_OUT_OF_SCOPE"

        case .approvalRequired: return "APPROVAL_REQUIRED"
        case .handoverConsentRequired: return "HANDOVER_CONSENT_REQUIRED"
        case .ticketNotApproved: return "TICKET_NOT_APPROVED"
        case .ticketExpired: return "TICKET_EXPIRED"
        }
    }

    public var errorDescription: String? {
        switch self {
        case .targetVerificationFailed(let reason, let status):
            return "TARGET_VERIFICATION_FAILED: Live UI element failed verification (status: \(status)): \(reason) Next: capture a fresh snapshot, then retry the action."
        case .tamperedTargetDigest(let ticketId, let expected, let actual):
            return "TAMPERED_TARGET_DIGEST: Ticket '\(ticketId)' target digest does not match. Expected '\(expected)', computed '\(actual)'. Next: reject this ticket and run the action again to get a new one."
        case .tamperedArgumentsDigest(let ticketId, let expected, let actual):
            return "TAMPERED_ARGUMENTS_DIGEST: Ticket '\(ticketId)' arguments digest does not match. Expected '\(expected)', computed '\(actual)'. Next: reject this ticket and run the action again to get a new one."
        case .ticketAlreadyConsumed(let ticketId, let at):
            let atStr = at.map { " at \($0)" } ?? ""
            return "TICKET_ALREADY_CONSUMED: Approval ticket '\(ticketId)' has already been used\(atStr). Next: run the action again, then approve the new ticket."
        case .ticketRejected(let ticketId, let reason):
            return "TICKET_REJECTED: Approval ticket '\(ticketId)' was rejected: \(reason ?? "No reason given"). Next: run the action again if it should still happen."
        case .ticketInvalidated(let ticketId, let reason):
            return "TICKET_INVALIDATED: Approval ticket '\(ticketId)' was invalidated: \(reason) Next: run the action again to create a new ticket."
        case .lockAcquisitionFailed(let ticketId, let errno):
            return "LOCK_ACQUISITION_FAILED: Failed to acquire the lock for ticket '\(ticketId)' (errno: \(errno)). Next: retry. If it keeps failing, stop the other process using that ticket file."
        case .actionExecutionFailed(let action, let reason):
            return "ACTION_FAILED: Action '\(action)' failed: \(reason) Next: read the reason, capture a fresh snapshot if the screen changed, then retry."
        case .storageIOError(let reason):
            return "STORAGE_IO_ERROR: \(reason) Next: free disk space, confirm this user can write the temporary directory, then retry."
        case .serializationError(let reason):
            return "SERIALIZATION_ERROR: \(reason) Next: retry the command."
        case .internalError(let reason):
            return "INTERNAL_ERROR: \(reason) Next: retry the command. If it keeps failing, quit and start \(CorridorIdentity.command) again."
        case .humanTakeoverActive(let sessionId, let reason):
            return "HUMAN_TAKEOVER_ACTIVE: A person holds session '\(sessionId)': \(reason). Mutating actions are paused. Next: run \(CorridorIdentity.command) release-takeover --session \(sessionId), then retry."
        case .handoverInterrupted(let action, let reason):
            return "HANDOVER_INTERRUPTED: Shared-desktop handover for '\(action)' aborted immediately without re-stealing focus: \(reason) Outcome is unknown. Next: inspect the target app, run '\(CorridorIdentity.command) release-takeover' and re-grant handover if needed."
        case .userInputActive(let action, let reason):
            return "USER_INPUT_ACTIVE: Refusing '\(action)' because live human keyboard or pointer activity was detected: \(reason) Next: wait for the operator to finish typing or clicking, then retry."

        case .missingArgument(let arg, let usage):
            return "MISSING_ARGUMENT: Missing required argument '\(arg)'. Usage: \(usage) Next: pass that argument and retry."
        case .invalidParameter(let param, let reason):
            return "INVALID_PARAMETER: Invalid value for parameter '\(param)': \(reason) Next: correct it and retry."
        case .invalidSessionId(let sessionId, let reason):
            return "INVALID_SESSION_ID: Session ID '\(sessionId)' is invalid: \(reason) Next: use letters, numbers, '-' or '_' and at most 64 characters."
        case .invalidTicketId(let ticketId, let reason):
            return "INVALID_TICKET_ID: Ticket ID '\(ticketId)' is invalid: \(reason) Next: copy the ticket id from the approval response and retry."
        case .invalidKeyCombo(let combo, let reason):
            return "INVALID_KEY_COMBO: Key combination '\(combo)' is invalid: \(reason) Next: use a combo such as cmd+c, return, or tab."
        case .destructiveShortcutBlocked(let combo):
            return "DESTRUCTIVE_SHORTCUT_BLOCKED: Shortcut '\(combo)' stays blocked. Next: choose a shortcut that does not quit, close, or force-quit, then retry."
        case .ambiguousApplication(let query, let candidates):
            let list = candidates.map { "\($0.name) (PID: \($0.pid))" }.joined(separator: ", ")
            return "AMBIGUOUS_APP_NAME: '\(query)' matches more than one app. Candidates: [\(list)]. Next: run \(CorridorIdentity.command) list-apps and pass the PID or bundle id."
        case .pilotKeyboardDisabled(let action, let reason):
            return "PILOT_KEYBOARD_DISABLED: Keyboard input for '\(action)' is off on this launch. \(reason) Next: start \(CorridorIdentity.command) mcp --interaction-mode handover (or isolated), or use set-value to write the accessibility value without keystrokes."
        case .sharedInputRequiresHandover(let action, let reason):
            return "SHARED_INPUT_REQUIRES_HANDOVER: Action '\(action)' requires foreground focus or shared keyboard input and is blocked in background mode. \(reason) Next: use set-value or click for background-safe work, grant short handover via '\(CorridorIdentity.command) handover --grant --app <App>' with '--interaction-mode handover', or run in an isolated user session/VM with '--interaction-mode isolated --confirm-isolated-session'."
        case .isolatedSessionUnconfirmed(let reason):
            return "ISOLATED_SESSION_UNCONFIRMED: '--interaction-mode isolated' requires a virtual machine or explicit operator confirmation: \(reason) Next: use '--interaction-mode background' (default) or '--interaction-mode handover' on a shared Mac, or pass '--confirm-isolated-session' on a dedicated automation Mac."
        case .unsupportedOperation(let op, let reason):
            return "UNSUPPORTED_OPERATION: Operation '\(op)' is unsupported: \(reason)"
        case .invalidStatusTransition(let ticketId, let from, let to):
            return "INVALID_STATUS_TRANSITION: Cannot move ticket '\(ticketId)' from '\(from)' to '\(to)'. Next: run \(CorridorIdentity.command) ticket \(ticketId) and follow the status it shows."
        case .actionMismatch(let ticketId, let expected, let actual):
            return "ACTION_MISMATCH: Ticket '\(ticketId)' was authorized for action '\(actual)', but execution requested '\(expected)'. Next: retry the authorized action, or run the action you want and approve that new ticket."
        case .targetMismatch(let ticketId, let expected, let actual):
            return "TARGET_MISMATCH: Ticket '\(ticketId)' target ref mismatch. Expected '\(expected)', got '\(actual)'. Next: retry with the same ref the ticket was created for."
        case .sessionScopeMismatch(let ticketId, let expected, let actual):
            return "SESSION_SCOPE_MISMATCH: Ticket '\(ticketId)' was created in session '\(actual)', but this call used session '\(expected)'. Next: retry in the session that created the ticket."
        case .callerScopeMismatch(let ticketId, let expected, let actual):
            return "CALLER_SCOPE_MISMATCH: Ticket '\(ticketId)' belongs to caller '\(actual)', but execution was attempted by '\(expected)'. Next: retry from the same caller that created the ticket."
        case .spaceScopeMismatch(let ticketId, let expected, let actual):
            return "SPACE_SCOPE_MISMATCH: Ticket '\(ticketId)' was created under broker context '\(actual)', but this call used '\(expected)'. Next: retry with the same broker file, or unset LACONIQ_MCP_BROKER_CONTEXT and start again."
        case .auditRecordingFailed(let reason, let uncertainOutcome):
            return "AUDIT_RECORDING_FAILED: \(reason)\(uncertainOutcome ? " The desktop may already have changed." : "") Next: fix audit-file permissions for this user, check the screen, then retry only if the action did not already happen."

        case .applicationNotFound(let query):
            return "APP_NOT_FOUND: Application '\(query)' was not found or is not running. Next: open the app, or run \(CorridorIdentity.command) list-apps and pass a listed PID or bundle id."
        case .windowNotFound(let windowId):
            return "WINDOW_NOT_FOUND: Window '\(windowId)' was not found. Next: run \(CorridorIdentity.command) list-windows and pass a listed window id."
        case .elementNotFound(let refId):
            return "ELEMENT_NOT_FOUND: Element with reference ID '\(refId)' not found. Next: capture a fresh snapshot, then retry with a new ref."
        case .sessionNotFound(let sessionId):
            return "SESSION_NOT_FOUND: Session '\(sessionId)' not found. Next: capture a snapshot in that session, then retry."
        case .sessionExpired(let sessionId, let at):
            return "SESSION_EXPIRED: Session '\(sessionId)' expired at \(at). Sessions last 15 minutes, the same window as approval tickets. Next: capture a fresh snapshot, then retry."
        case .locatorExpired(let refId, let at):
            return "LOCATOR_EXPIRED: Locator '\(refId)' expired at \(at). Locators last 15 minutes, the same window as approval tickets. Next: capture a fresh snapshot, then retry."
        case .ticketNotFound(let ticketId):
            return "TICKET_NOT_FOUND: Approval ticket '\(ticketId)' was not found. Next: check the id. If it expired, run the action again."

        case .permissionDenied(let reason):
            return "PERMISSION_DENIED: Accessibility permission denied: \(reason) Next: turn on the app that starts \(CorridorIdentity.displayName) in System Settings -> Privacy & Security -> Accessibility, then retry."
        case .storagePermissionDenied(let path, let reason):
            return "STORAGE_PERMISSION_DENIED: Storage permission denied for '\(path)': \(reason) Next: make the directory mode 0700 and the files mode 0600, owned by this user, then retry."
        case .insecureStorage(let reason):
            return "INSECURE_STORAGE: Insecure storage state detected: \(reason) Next: replace the storage directory so this user owns it, mode 0700, then retry."
        case .appOutOfScope(let app, let allowed):
            return "APP_OUT_OF_SCOPE: Target application '\(app)' is outside configured --allow-app scope [\(allowed.joined(separator: ", "))]. Next: target an allowed application or adjust --allow-app."

        case .approvalRequired(let ticket):
            return "APPROVAL_REQUIRED: Action '\(ticket.action)' requires approval. Created ticket: \(ticket.ticketId). Next: \(CorridorIdentity.approveInstruction(ticketId: ticket.ticketId))"
        case .handoverConsentRequired(let action, let app, let reason):
            return "HANDOVER_CONSENT_REQUIRED: Action '\(action)' on '\(app)' requires an active operator handover grant. \(reason) Next: run '\(CorridorIdentity.command) handover --grant --app \(app) --ttl 120' and retry."
        case .ticketNotApproved(let ticketId, let current):
            return "TICKET_NOT_APPROVED: Ticket '\(ticketId)' cannot be executed because status is '\(current)'. Next: a person runs \(CorridorIdentity.command) approve \(ticketId), then retry with approval_ticket."
        case .ticketExpired(let ticketId, let at):
            return "TICKET_EXPIRED: Approval ticket '\(ticketId)' expired at \(at). Tickets last 15 minutes, the same window as element locators. Next: run the action again, then approve the new ticket."
        }
    }

    // MARK: - Error Mapping Conversions

    public static func from(driverError: DriverError) -> ServiceError {
        switch driverError {
        case .applicationNotFound(let q):
            return .applicationNotFound(query: q.name ?? "\(q.pid ?? 0)")
        case .ambiguousApplicationName(let q, let candidates):
            return .ambiguousApplication(query: q.name ?? "\(q.pid ?? 0)", candidates: candidates)
        case .windowNotFound(let winId):
            return .windowNotFound(windowId: winId)
        case .elementNotFound(let ref):
            return .elementNotFound(refId: ref)
        case .targetVerificationFailed(let reason):
            return .targetVerificationFailed(reason: reason, status: "target_verification_failed")
        case .permissionDenied(let reason):
            return .permissionDenied(reason: reason)
        case .invalidKeyCombo(let combo, let reason):
            return .invalidKeyCombo(combo: combo, reason: reason)
        case .destructiveShortcutBlocked(let combo):
            return .destructiveShortcutBlocked(combo: combo)
        case .pilotKeyboardDisabled(let act, let reason):
            return .pilotKeyboardDisabled(action: act, reason: reason)
        case .sharedInputRequiresHandover(let act, let reason):
            return .sharedInputRequiresHandover(action: act, reason: reason)
        case .handoverConsentRequired(let act, let app, let reason):
            return .handoverConsentRequired(action: act, app: app, reason: reason)
        case .handoverInterrupted(let act, let reason):
            return .handoverInterrupted(action: act, reason: reason)
        case .userInputActive(let act, let reason):
            return .userInputActive(action: act, reason: reason)
        case .unsupportedOperation(let op, let reason):
            return .unsupportedOperation(operation: op, reason: reason)
        case .actionExecutionFailed(let act, let reason):
            return .actionExecutionFailed(action: act, reason: reason)
        default:
            return .internalError(reason: driverError.localizedDescription)
        }
    }

    public static func from(refStoreError: ReferenceStoreError) -> ServiceError {
        switch refStoreError {
        case .invalidSessionId(let id, let reason):
            return .invalidSessionId(sessionId: id, reason: reason)
        case .sessionNotFound(let id):
            return .sessionNotFound(sessionId: id)
        case .sessionExpired(let id, let at):
            return .sessionExpired(sessionId: id, expiredAt: at)
        case .locatorNotFound(let ref, _):
            return .elementNotFound(refId: ref)
        case .locatorExpired(let ref, let at):
            return .locatorExpired(refId: ref, expiredAt: at)
        case .insecureDirectoryPermissions, .insecureFilePermissions:
            return .storagePermissionDenied(path: "session", reason: refStoreError.localizedDescription)
        case .insecureDirectoryOwner, .insecureFileOwner, .insecureDirectoryType, .insecureFileType:
            return .insecureStorage(reason: refStoreError.localizedDescription)
        case .storageIOError(let reason):
            return .storageIOError(reason: reason)
        case .serializationError(let reason):
            return .serializationError(reason: reason)
        default:
            return .internalError(reason: refStoreError.localizedDescription)
        }
    }

    public static func from(approvalError: ApprovalError) -> ServiceError {
        switch approvalError {
        case .ticketNotFound(let id):
            return .ticketNotFound(ticketId: id)
        case .ticketAlreadyExists(let id):
            return .storageIOError(reason: "Ticket '\(id)' already exists on disk.")
        case .ticketAlreadyConsumed(let id, let at):
            return .ticketAlreadyConsumed(ticketId: id, consumedAt: at)
        case .ticketExpired(let id, let at):
            return .ticketExpired(ticketId: id, expiresAt: at)
        case .ticketRejected(let id, let r):
            return .ticketRejected(ticketId: id, reason: r)
        case .ticketInvalidated(let id, let r):
            return .ticketInvalidated(ticketId: id, reason: r)
        case .ticketNotApproved(let id, let cur):
            return .ticketNotApproved(ticketId: id, currentStatus: cur.rawValue)
        case .invalidStatusTransition(let id, let from, let to):
            return .invalidStatusTransition(ticketId: id, from: from.rawValue, to: to.rawValue)
        case .tamperedTargetDigest(let id, let exp, let act):
            return .tamperedTargetDigest(ticketId: id, expected: exp, actual: act)
        case .tamperedArgumentsDigest(let id, let exp, let act):
            return .tamperedArgumentsDigest(ticketId: id, expected: exp, actual: act)
        case .actionMismatch(let id, let exp, let act):
            return .actionMismatch(ticketId: id, expected: exp, actual: act)
        case .targetMismatch(let id, let exp, let act):
            return .targetMismatch(ticketId: id, expectedRefId: exp, actualRefId: act)
        case .sessionScopeMismatch(let id, let exp, let act):
            return .sessionScopeMismatch(ticketId: id, expectedSession: exp, actualSession: act)
        case .callerScopeMismatch(let id, let exp, let act):
            return .callerScopeMismatch(ticketId: id, expectedCaller: exp, actualCaller: act)
        case .spaceScopeMismatch(let id, let exp, let act):
            return .spaceScopeMismatch(ticketId: id, expectedSpace: exp, actualSpace: act)
        case .targetVerificationFailed(_, let reason, let status):
            return .targetVerificationFailed(reason: reason, status: status)
        case .lockAcquisitionFailed(let id, let err):
            return .lockAcquisitionFailed(ticketId: id, errno: err)
        case .storagePermissionDenied(let p, let r):
            return .storagePermissionDenied(path: p, reason: r)
        case .storageDirectoryOwnershipMismatch(_, let exp, let act):
            return .insecureStorage(reason: "UID mismatch: expected \(exp), got \(act)")
        case .serializationError(_, let r):
            return .serializationError(reason: r)
        @unknown default:
            return .internalError(reason: approvalError.localizedDescription)
        }
    }
}

// MARK: - Desktop Service Protocol Interface

public protocol DesktopServiceProtocol: Sendable {
    func status(promptIfNeeded: Bool) throws -> DriverPermissionStatus
    func permissions(promptIfNeeded: Bool) throws -> DriverPermissionStatus
    func listApplications() throws -> [AppInfo]
    func listWindows() throws -> [WindowInfo]
    func snapshot(app: String, options: SnapshotOptions, sessionId: String?) throws -> SnapshotResult

    func click(refId: String, headed: Bool, sessionId: String?) throws -> ServiceActionResult
    func setValue(refId: String, value: String, sessionId: String?) throws -> ServiceActionResult
    func focus(refId: String, sessionId: String?) throws -> ServiceActionResult
    func type(refId: String, text: String, options: TypeOptions, sessionId: String?) throws -> ServiceActionResult
    func press(combo: String, app: String?, windowId: String?, sessionId: String?) throws -> ServiceActionResult

    func approveTicket(ticketId: String, approvedBy: String?) throws -> ApprovalTicket
    func rejectTicket(ticketId: String, rejectedBy: String?, reason: String?) throws -> ApprovalTicket
    func executeTicket(
        ticketId: String,
        expectedAction: String?,
        expectedRefId: String?,
        expectedArguments: [String: String]?,
        sessionId: String?,
        callerId: String?,
        spaceId: String?
    ) throws -> ActionExecutionResult
    func getTicket(ticketId: String) throws -> ApprovalTicket?
    func listTickets(status: TicketStatus?) throws -> [ApprovalTicket]

    func diffSnapshots(base: SnapshotResult, target: SnapshotResult) -> SnapshotDiffResult
    func queryElements(snapshot: SnapshotResult, criteria: ElementQueryCriteria) -> [ElementQueryResult]
    func verifyState(refId: String, expectedRole: String?, expectedValue: String?, expectedDesc: String?, sessionId: String?) throws -> StateVerificationResult

    func initiateTakeover(sessionId: String, operatorId: String, reason: String?) throws -> SessionLockRecord
    func releaseTakeover(sessionId: String, checkpoint: String?) throws -> SessionLockRecord
    func getSessionControlStatus(sessionId: String) throws -> SessionLockRecord
    func selfHealLocator(locator: ElementLocator, sessionId: String?) throws -> ElementLocator
    func cleanupExpiredState() throws -> CleanupSummary
}

public struct CleanupSummary: Codable, Equatable, Sendable {
    public let purgedTickets: Int
    public let sweptSessions: Int

    public init(purgedTickets: Int, sweptSessions: Int) {
        self.purgedTickets = purgedTickets
        self.sweptSessions = sweptSessions
    }
}

extension DesktopServiceProtocol {
    public func executeTicket(ticketId: String) throws -> ActionExecutionResult {
        try executeTicket(
            ticketId: ticketId,
            expectedAction: nil,
            expectedRefId: nil,
            expectedArguments: nil,
            sessionId: nil,
            callerId: nil,
            spaceId: nil
        )
    }

    public func status() throws -> DriverPermissionStatus {
        try status(promptIfNeeded: false)
    }

    public func permissions() throws -> DriverPermissionStatus {
        try permissions(promptIfNeeded: true)
    }

    public func snapshot(app: String) throws -> SnapshotResult {
        try snapshot(app: app, options: .default, sessionId: nil)
    }

    public func click(refId: String) throws -> ServiceActionResult {
        try click(refId: refId, headed: false, sessionId: nil)
    }

    public func setValue(refId: String, value: String) throws -> ServiceActionResult {
        try setValue(refId: refId, value: value, sessionId: nil)
    }

    public func focus(refId: String) throws -> ServiceActionResult {
        try focus(refId: refId, sessionId: nil)
    }

    public func type(refId: String, text: String) throws -> ServiceActionResult {
        try type(refId: refId, text: text, options: .default, sessionId: nil)
    }

    public func press(combo: String, app: String?) throws -> ServiceActionResult {
        try press(combo: combo, app: app, windowId: nil, sessionId: nil)
    }
}
