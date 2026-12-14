import Foundation

// MARK: - Workflow Phase State Machine

/// Durable workflow phases as specified in Strategy C:
/// REQUESTED -> VALIDATED -> SESSION_READY -> EXECUTING -> AWAITING_APPROVAL -> VERIFYING -> COMPLETED / BLOCKED / FAILED / CANCELLED
public enum WorkflowPhase: String, Codable, Equatable, Sendable {
    case requested = "REQUESTED"
    case validated = "VALIDATED"
    case sessionReady = "SESSION_READY"
    case executing = "EXECUTING"
    case awaitingApproval = "AWAITING_APPROVAL"
    case verifying = "VERIFYING"
    case completed = "COMPLETED"
    case blocked = "BLOCKED"
    case failed = "FAILED"
    case cancelled = "CANCELLED"

    public var isTerminal: Bool {
        self == .completed || self == .blocked || self == .failed || self == .cancelled
    }

    public func canTransition(to next: WorkflowPhase) -> Bool {
        if isTerminal { return false }
        switch (self, next) {
        case (.requested, .validated), (.requested, .failed), (.requested, .cancelled):
            return true
        case (.validated, .sessionReady), (.validated, .failed), (.validated, .cancelled):
            return true
        case (.sessionReady, .executing), (.sessionReady, .blocked), (.sessionReady, .cancelled):
            return true
        case (.executing, .awaitingApproval), (.executing, .verifying), (.executing, .failed), (.executing, .cancelled):
            return true
        case (.awaitingApproval, .executing), (.awaitingApproval, .blocked), (.awaitingApproval, .cancelled):
            return true
        case (.verifying, .completed), (.verifying, .executing), (.verifying, .failed), (.verifying, .blocked):
            return true
        default:
            return false
        }
    }
}

// MARK: - Workflow Checkpoint

public struct WorkflowCheckpoint: Codable, Equatable, Sendable {
    public let checkpointId: String
    public let runId: String
    public var phase: WorkflowPhase
    public var stepIndex: Int
    public var lastVerifiedOutcome: StateVerificationOutcome?
    public var completedSideEffects: [String]
    public var pendingTicketId: String?
    public var retryCount: Int
    public var maxBudget: Int
    public var updatedAt: Double

    enum CodingKeys: String, CodingKey {
        case checkpointId = "checkpoint_id"
        case runId = "run_id"
        case phase
        case stepIndex = "step_index"
        case lastVerifiedOutcome = "last_verified_outcome"
        case completedSideEffects = "completed_side_effects"
        case pendingTicketId = "pending_ticket_id"
        case retryCount = "retry_count"
        case maxBudget = "max_budget"
        case updatedAt = "updated_at"
    }

    public init(
        checkpointId: String = UUID().uuidString,
        runId: String,
        phase: WorkflowPhase = .requested,
        stepIndex: Int = 0,
        lastVerifiedOutcome: StateVerificationOutcome? = nil,
        completedSideEffects: [String] = [],
        pendingTicketId: String? = nil,
        retryCount: Int = 0,
        maxBudget: Int = 20,
        updatedAt: Double = Date().timeIntervalSince1970
    ) {
        self.checkpointId = checkpointId
        self.runId = runId
        self.phase = phase
        self.stepIndex = stepIndex
        self.lastVerifiedOutcome = lastVerifiedOutcome
        self.completedSideEffects = completedSideEffects
        self.pendingTicketId = pendingTicketId
        self.retryCount = retryCount
        self.maxBudget = maxBudget
        self.updatedAt = updatedAt
    }

    public mutating func transition(to next: WorkflowPhase) throws {
        guard phase.canTransition(to: next) else {
            throw ServiceError.invalidStatusTransition(
                ticketId: checkpointId,
                from: phase.rawValue,
                to: next.rawValue
            )
        }
        self.phase = next
        self.updatedAt = Date().timeIntervalSince1970
    }
}
