import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// MARK: - Enterprise 3-Mode Desktop Execution Architecture

/// Defines how LaconIQ Corridor interacts with the host desktop session.
///
/// - `background`: Default enterprise mode. Never activates windows, never changes frontmost app
///   or keyboard focus, and never synthesizes hardware keyboard/pointer events. Supports read-only
///   inspection, jailed filesystem/process operations, and direct background AX element mutations
///   (`click` via `AXPress`/`AXConfirm`, `set-value` via `kAXValueAttribute`).
/// - `handover`: Short, explicit operator-consented shared-desktop handover. Requires a live
///   `HandoverGrant` on disk, verifies human HID quiet window before activation, posts keystrokes
///   directly to the target PID, and aborts immediately without re-activating if focus drifts or
///   physical human input occurs.
/// - `isolated`: Dedicated automation Mac, dedicated macOS user session, or virtual machine.
///   Requires hardware VM detection or explicit `--confirm-isolated-session` attestation.
public enum DesktopInteractionMode: String, Codable, Equatable, Sendable {
    case background
    case handover
    case isolated
}

public struct HandoverGrant: Codable, Equatable, Sendable {
    public let grantId: String
    public let sessionId: String
    public let allowedApp: String
    public let allowedWindowId: String?
    public let grantedBy: String
    public let createdAt: Double
    public let expiresAt: Double
    public var status: String // "active", "revoked", "interrupted"
    public var interruptionReason: String?

    public var isExpired: Bool {
        Date().timeIntervalSince1970 > expiresAt
    }

    public var isActive: Bool {
        status == "active" && !isExpired
    }

    public init(
        grantId: String = "hov_\(UUID().uuidString.lowercased().prefix(12))",
        sessionId: String,
        allowedApp: String,
        allowedWindowId: String? = nil,
        grantedBy: String = "local_operator",
        createdAt: Double = Date().timeIntervalSince1970,
        expiresAt: Double,
        status: String = "active",
        interruptionReason: String? = nil
    ) {
        self.grantId = grantId
        self.sessionId = sessionId
        self.allowedApp = allowedApp
        self.allowedWindowId = allowedWindowId
        self.grantedBy = grantedBy
        self.createdAt = createdAt
        self.expiresAt = expiresAt
        self.status = status
        self.interruptionReason = interruptionReason
    }
}

/// Manages mode-0600 `handover-consent.json` grants for `--interaction-mode handover`.
public final class HandoverConsentStore: @unchecked Sendable {
    public static let defaultTTL: TimeInterval = 120.0
    public static let maxTTL: TimeInterval = 900.0
    private static let filename = "handover-consent.json"

    public let baseDirectory: URL
    private let lock = NSLock()

    public init(baseDirectory: URL? = nil) {
        if let dir = baseDirectory {
            self.baseDirectory = dir
        } else {
            self.baseDirectory = CorridorIdentity.storageDirectoryURL()
        }
    }

    private var fileURL: URL {
        baseDirectory.appendingPathComponent(Self.filename, isDirectory: false)
    }

    @discardableResult
    public func grant(
        sessionId: String = "default",
        allowedApp: String,
        allowedWindowId: String? = nil,
        ttl: TimeInterval = HandoverConsentStore.defaultTTL,
        grantedBy: String = "local_operator"
    ) throws -> HandoverGrant {
        let trimmedApp = allowedApp.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedApp.isEmpty else {
            throw ServiceError.invalidParameter(parameter: "app", reason: "Handover grant requires a non-empty target app identifier.")
        }
        let clampedTTL = min(Self.maxTTL, max(1.0, ttl))
        let now = Date().timeIntervalSince1970
        let grant = HandoverGrant(
            sessionId: sessionId,
            allowedApp: trimmedApp,
            allowedWindowId: allowedWindowId?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true ? nil : allowedWindowId,
            grantedBy: grantedBy,
            createdAt: now,
            expiresAt: now + clampedTTL,
            status: "active"
        )
        lock.lock()
        defer { lock.unlock() }
        var map = loadAllLocked()
        map[sessionId] = grant
        try saveAllLocked(map)
        return grant
    }

    @discardableResult
    public func revoke(sessionId: String = "default", reason: String? = nil) throws -> HandoverGrant? {
        lock.lock()
        defer { lock.unlock() }
        var map = loadAllLocked()
        guard var existing = map[sessionId] else { return nil }
        existing.status = "revoked"
        existing.interruptionReason = reason ?? "Revoked by operator."
        map[sessionId] = existing
        try saveAllLocked(map)
        return existing
    }

    @discardableResult
    public func markInterrupted(sessionId: String = "default", reason: String) -> HandoverGrant? {
        lock.lock()
        defer { lock.unlock() }
        var map = loadAllLocked()
        if var existing = map[sessionId] {
            existing.status = "interrupted"
            existing.interruptionReason = reason
            map[sessionId] = existing
            try? saveAllLocked(map)
            return existing
        }
        if var wildcard = map["*"] {
            wildcard.status = "interrupted"
            wildcard.interruptionReason = reason
            map["*"] = wildcard
            try? saveAllLocked(map)
            return wildcard
        }
        return nil
    }

    public func currentGrant(sessionId: String = "default") -> HandoverGrant? {
        lock.lock()
        defer { lock.unlock() }
        let map = loadAllLocked()
        return map[sessionId] ?? map["default"] ?? map["*"]
    }

    public func requireMatchingActiveGrant(
        sessionId: String,
        targetPid: Int32,
        targetBundleId: String?,
        targetAppName: String?,
        targetWindowId: String?,
        action: String
    ) throws -> HandoverGrant {
        lock.lock()
        let map = loadAllLocked()
        lock.unlock()

        let candidate = map[sessionId] ?? map["default"] ?? map["*"]
        guard let grant = candidate else {
            let targetDesc = targetAppName ?? targetBundleId ?? "PID \(targetPid)"
            throw ServiceError.handoverConsentRequired(
                action: action,
                app: targetDesc,
                reason: "No active shared-desktop handover grant exists for session '\(sessionId)'."
            )
        }
        if grant.status == "interrupted" {
            throw ServiceError.handoverInterrupted(
                action: action,
                reason: grant.interruptionReason ?? "Previous shared-desktop handover was interrupted by focus drift or user input."
            )
        }
        guard grant.isActive else {
            let targetDesc = targetAppName ?? targetBundleId ?? "PID \(targetPid)"
            throw ServiceError.handoverConsentRequired(
                action: action,
                app: targetDesc,
                reason: grant.isExpired ? "Shared-desktop handover grant '\(grant.grantId)' expired." : "Shared-desktop handover grant '\(grant.grantId)' is \(grant.status)."
            )
        }

        let allowed = grant.allowedApp.lowercased()
        if allowed != "*" {
            let pidMatches = (allowed == "\(targetPid)" || allowed == "pid:\(targetPid)")
            let bundleMatches = (targetBundleId?.lowercased() == allowed)
            let nameMatches: Bool = {
                guard let name = targetAppName?.lowercased(), !name.isEmpty else { return false }
                return name == allowed || name.contains(allowed)
            }()
            if !pidMatches && !bundleMatches && !nameMatches {
                let actual = targetAppName ?? targetBundleId ?? "PID \(targetPid)"
                throw ServiceError.handoverConsentRequired(
                    action: action,
                    app: actual,
                    reason: "Active handover grant '\(grant.grantId)' covers '\(grant.allowedApp)', not '\(actual)'."
                )
            }
        }

        if let requiredWin = grant.allowedWindowId, !requiredWin.isEmpty {
            if let actualWin = targetWindowId, !actualWin.isEmpty, actualWin != requiredWin {
                throw ServiceError.handoverConsentRequired(
                    action: action,
                    app: grant.allowedApp,
                    reason: "Active handover grant '\(grant.grantId)' is scoped to window '\(requiredWin)', not '\(actualWin)'."
                )
            }
        }

        return grant
    }

    private func loadAllLocked() -> [String: HandoverGrant] {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([String: HandoverGrant].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private func saveAllLocked(_ map: [String: HandoverGrant]) throws {
        if !FileManager.default.fileExists(atPath: baseDirectory.path) {
            try FileManager.default.createDirectory(
                at: baseDirectory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        _ = chmod(baseDirectory.path, mode_t(0o700))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(map)
        try data.write(to: fileURL, options: .atomic)
        _ = chmod(fileURL.path, mode_t(0o600))
    }
}

/// Verifies isolated execution environment (`--interaction-mode isolated`).
public enum IsolationAttestor {
    public static func isHardwareVirtualMachine() -> Bool {
        #if os(macOS)
        var hvPresent: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("kern.hv_vmm_present", &hvPresent, &size, nil, 0) == 0 && hvPresent == 1 {
            return true
        }
        var modelLen: Int = 0
        if sysctlbyname("hw.model", nil, &modelLen, nil, 0) == 0 && modelLen > 0 {
            var buf = [CChar](repeating: 0, count: modelLen)
            if sysctlbyname("hw.model", &buf, &modelLen, nil, 0) == 0 {
                let model = String(cString: buf)
                if model.hasPrefix("VirtualMac") || model.localizedCaseInsensitiveContains("VMware") || model.localizedCaseInsensitiveContains("Parallels") {
                    return true
                }
            }
        }
        return false
        #else
        return false
        #endif
    }

    public static func assertIsolatedSessionConfirmed(
        isMock: Bool,
        explicitConfirmationFlag: Bool,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws {
        if isMock || explicitConfirmationFlag {
            return
        }
        if environment["CORRIDOR_CONFIRM_ISOLATED_SESSION"] == "1" {
            return
        }
        if isHardwareVirtualMachine() {
            return
        }
        throw ServiceError.isolatedSessionUnconfirmed(
            reason: "Host is a physical macOS session without VM attestation."
        )
    }
}
