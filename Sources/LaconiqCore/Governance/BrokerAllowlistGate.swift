import Foundation

// MARK: - Gate Decision & Denial Reasons

public enum GateDecision: Equatable, Sendable {
    case allowed(canonicalName: String)
    case denied(reason: GateDenialReason)
}

public enum GateDenialReason: Equatable, Sendable {
    case killSwitchEngaged(reason: String)
    case notAllowlisted(toolName: String)
    case budgetExhausted(callsMade: Int, budget: Int)

    public var errorCode: String {
        switch self {
        case .killSwitchEngaged:
            return "KILL_SWITCH_ENGAGED"
        case .notAllowlisted:
            return "TOOL_NOT_ALLOWLISTED"
        case .budgetExhausted:
            return "CALL_BUDGET_EXHAUSTED"
        }
    }

    public var message: String {
        switch self {
        case .killSwitchEngaged(let reason):
            return "The kill switch is on (\(reason)). Desktop actions are stopped. Next: remove the kill switch file or clear kill_switch_engaged in the broker file, then retry."
        case .notAllowlisted(let name):
            return "Tool '\(name)' is not in the broker allowlist. Next: add it to the file named by LACONIQ_MCP_BROKER_CONTEXT, or unset that variable and start again. \(CorridorIdentity.displayName) starts without a broker file."
        case .budgetExhausted(let callsMade, let budget):
            return "The broker call budget for this turn is used up (\(callsMade)/\(budget)). Next: start a new turn, or raise the budget in the broker file, then retry."
        }
    }
}

// MARK: - Broker Allowlist Gate

public final class BrokerAllowlistGate: MCPToolFilter, @unchecked Sendable {
    private let lock = NSLock()
    private var policy: EffectivePolicy
    public let killSwitchController: KillSwitchController
    private var callsMade: Int = 0
    private let policyProvider: (@Sendable () -> EffectivePolicy)?

    public var currentCallsMade: Int {
        lock.lock()
        defer { lock.unlock() }
        return callsMade
    }

    public init(
        policy: EffectivePolicy = EffectivePolicy(),
        killSwitchController: KillSwitchController? = nil,
        policyProvider: (@Sendable () -> EffectivePolicy)? = nil
    ) {
        self.policy = policy
        self.killSwitchController = killSwitchController ?? KillSwitchController()
        self.policyProvider = policyProvider
    }

    // MARK: - MCPToolFilter Conformance (Refusal-by-Invisibility)

    public func isToolAllowed(_ toolName: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        if killSwitchController.isEngaged {
            return false
        }

        let currentPolicy = policyProvider?() ?? policy
        if currentPolicy.killSwitchEngaged {
            return false
        }

        if callsMade >= currentPolicy.perTurnCallBudget {
            return false
        }

        let canonical = Self.canonicalizeToolName(toolName)
        return currentPolicy.isToolAllowed(canonical)
    }

    // MARK: - Detailed Evaluation for tools/call

    public func evaluateToolCall(_ toolName: String) -> GateDecision {
        lock.lock()
        defer { lock.unlock() }

        if killSwitchController.isEngaged {
            let reason = killSwitchController.engagementReason ?? "kill switch engaged"
            return .denied(reason: .killSwitchEngaged(reason: reason))
        }

        let currentPolicy = policyProvider?() ?? policy
        if currentPolicy.killSwitchEngaged {
            return .denied(reason: .killSwitchEngaged(reason: "policy flag kill_switch_engaged=true"))
        }

        if callsMade >= currentPolicy.perTurnCallBudget {
            return .denied(reason: .budgetExhausted(callsMade: callsMade, budget: currentPolicy.perTurnCallBudget))
        }

        let canonical = Self.canonicalizeToolName(toolName)
        guard currentPolicy.isToolAllowed(canonical) else {
            return .denied(reason: .notAllowlisted(toolName: toolName))
        }

        callsMade += 1
        return .allowed(canonicalName: canonical)
    }

    public func updatePolicy(_ newPolicy: EffectivePolicy) {
        lock.lock()
        defer { lock.unlock() }
        self.policy = newPolicy
    }

    public func resetCallCount() {
        lock.lock()
        defer { lock.unlock() }
        self.callsMade = 0
    }

    public static func canonicalizeToolName(_ name: String) -> String {
        var trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let slashIndex = trimmed.firstIndex(of: "/") {
            trimmed = String(trimmed[trimmed.index(after: slashIndex)...])
        } else if let doubleUnderscore = trimmed.range(of: "__") {
            trimmed = String(trimmed[doubleUnderscore.upperBound...])
        }
        trimmed = trimmed.replacingOccurrences(of: "-", with: "_")
        if !trimmed.hasPrefix("desktop_") {
            trimmed = "desktop_\(trimmed)"
        }
        return trimmed
    }
}
