import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// MARK: - Kill Switch Errors

public enum KillSwitchError: Error, LocalizedError, Equatable, Sendable {
    case invalidPath(String)
    case fileCreationFailed(path: String, errno: Int32)
    case permissionDenied(path: String)

    public var errorDescription: String? {
        switch self {
        case .invalidPath(let p):
            return "Invalid kill switch path: \(p)"
        case .fileCreationFailed(let p, let err):
            return "Failed to create kill switch file at '\(p)' (errno: \(err))."
        case .permissionDenied(let p):
            return "Permission denied accessing kill switch file at '\(p)'."
        }
    }
}

// MARK: - Kill Switch Controller

public final class KillSwitchController: @unchecked Sendable {
    public let killFilePath: URL?
    private let lock = NSLock()
    private var inMemoryEngaged: Bool = false
    private var manualEngagementReason: String? = nil
    private let contextChecker: (@Sendable () -> Bool)?

    public init(
        killFilePath: URL? = nil,
        contextChecker: (@Sendable () -> Bool)? = nil
    ) {
        if let customPath = killFilePath {
            self.killFilePath = customPath
        } else if let envPath = ProcessInfo.processInfo.environment["LACONIQ_KILL_SWITCH_FILE"], !envPath.isEmpty {
            self.killFilePath = URL(fileURLWithPath: envPath)
        } else {
            self.killFilePath = CorridorIdentity.storageDirectoryURL()
                .appendingPathComponent("kill_switch")
        }
        self.contextChecker = contextChecker
    }

    public var isEngaged: Bool {
        lock.lock()
        defer { lock.unlock() }

        if inMemoryEngaged { return true }
        if let checker = contextChecker, checker() { return true }
        if let path = killFilePath, FileManager.default.fileExists(atPath: path.path) {
            return true
        }
        return false
    }

    public var engagementReason: String? {
        lock.lock()
        defer { lock.unlock() }

        if inMemoryEngaged {
            return manualEngagementReason ?? "In-memory kill switch engaged."
        }
        if let checker = contextChecker, checker() {
            return "Kill switch engaged via broker context policy."
        }
        if let path = killFilePath, FileManager.default.fileExists(atPath: path.path) {
            return "Kill switch engaged via file: \(path.path)"
        }
        return nil
    }

    public func engage(reason: String? = "Live kill switch manually engaged.") {
        lock.lock()
        defer { lock.unlock() }
        inMemoryEngaged = true
        manualEngagementReason = reason
    }

    public func disarm() {
        lock.lock()
        defer { lock.unlock() }
        inMemoryEngaged = false
        manualEngagementReason = nil
    }

    public func createKillFile() throws {
        guard let path = killFilePath else {
            throw KillSwitchError.invalidPath("No kill file path configured.")
        }
        let dir = path.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [
            .posixPermissions: 0o700
        ])
        let fd = open(path.path, O_WRONLY | O_CREAT | O_TRUNC, S_IRUSR | S_IWUSR)
        guard fd >= 0 else {
            throw KillSwitchError.fileCreationFailed(path: path.path, errno: errno)
        }
        fchmod(fd, 0o600)
        close(fd)
    }

    public func removeKillFile() throws {
        guard let path = killFilePath else { return }
        if FileManager.default.fileExists(atPath: path.path) {
            try FileManager.default.removeItem(at: path)
        }
    }
}
