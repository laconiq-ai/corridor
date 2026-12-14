import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// MARK: - Session Control State

public enum SessionControlState: String, Codable, Equatable, Sendable {
    case available
    case agentLocked = "agent_locked"
    case humanTakeover = "human_takeover"
    case suspended
}

// MARK: - Session Lock Record

public struct SessionLockRecord: Codable, Equatable, Sendable {
    public let sessionId: String
    public var controlState: SessionControlState
    public var lockedBy: String?
    public var lockedAt: Double?
    public var expiresAt: Double?
    public var ownerPID: Int32?
    public var serverInstanceId: String?
    public var takeoverReason: String?
    public var takeoverAt: Double?
    public var lastVerifiedCheckpoint: String?

    enum CodingKeys: String, CodingKey {
        case sessionId = "session_id"
        case controlState = "control_state"
        case lockedBy = "locked_by"
        case lockedAt = "locked_at"
        case expiresAt = "expires_at"
        case ownerPID = "owner_pid"
        case serverInstanceId = "server_instance_id"
        case takeoverReason = "takeover_reason"
        case takeoverAt = "takeover_at"
        case lastVerifiedCheckpoint = "last_verified_checkpoint"
    }

    public init(
        sessionId: String,
        controlState: SessionControlState = .available,
        lockedBy: String? = nil,
        lockedAt: Double? = nil,
        expiresAt: Double? = nil,
        ownerPID: Int32? = nil,
        serverInstanceId: String? = nil,
        takeoverReason: String? = nil,
        takeoverAt: Double? = nil,
        lastVerifiedCheckpoint: String? = nil
    ) {
        self.sessionId = sessionId
        self.controlState = controlState
        self.lockedBy = lockedBy
        self.lockedAt = lockedAt
        self.expiresAt = expiresAt
        self.ownerPID = ownerPID
        self.serverInstanceId = serverInstanceId
        self.takeoverReason = takeoverReason
        self.takeoverAt = takeoverAt
        self.lastVerifiedCheckpoint = lastVerifiedCheckpoint
    }

    public var isExpired: Bool {
        isExpired(at: Date().timeIntervalSince1970)
    }

    public func isExpired(at now: Double) -> Bool {
        guard let exp = expiresAt else { return false }
        return now > exp
    }
}

// MARK: - Session Lock Manager

public final class SessionLockManager: @unchecked Sendable {
    /// Unique identifier generated once per process launch so restarted daemons recognize departed locks.
    public static let processServerInstanceId: String = UUID().uuidString.lowercased()
    /// Every lock file this manager owns is named `session-lock-<sessionId>.json` inside `baseDirectory`.
    public static let lockFilePrefix = "session-lock-"
    public static let lockFileSuffix = ".json"
    /// Cross-process guard file. Every lock read-modify-write and every sweep holds `flock(LOCK_EX)` on it,
    /// so a sweep can never remove a lock another process acquired after the sweep judged it stale.
    public static let guardFileName = ".session-locks.guard"

    /// Test-only seam: called by the sweep with the file name after it re-verified a stale file and just
    /// before it unlinks it, while the cross-process guard is held. Leave nil in production.
    public var sweepBeforeRemoveHookForTesting: ((String) -> Void)?

    public let baseDirectory: URL
    public let serverInstanceId: String
    private let lock = NSLock()
    private let defaultTTL: TimeInterval
    private let pidProvider: @Sendable () -> Int32
    private let processAliveChecker: @Sendable (Int32) -> Bool
    private let nowProvider: @Sendable () -> Double

    public init(
        baseDirectory: URL? = nil,
        defaultTTL: TimeInterval = CorridorIdentity.expiryWindow,
        serverInstanceId: String = SessionLockManager.processServerInstanceId,
        pidProvider: @escaping @Sendable () -> Int32 = { getpid() },
        processAliveChecker: (@Sendable (Int32) -> Bool)? = nil,
        nowProvider: @escaping @Sendable () -> Double = { Date().timeIntervalSince1970 }
    ) {
        if let dir = baseDirectory {
            self.baseDirectory = dir
        } else {
            let uid = getuid()
            self.baseDirectory = CorridorIdentity.storageDirectoryURL(uid: uid)
        }
        self.defaultTTL = defaultTTL
        self.serverInstanceId = serverInstanceId
        self.pidProvider = pidProvider
        self.processAliveChecker = processAliveChecker ?? { Self.defaultIsProcessAlive($0) }
        self.nowProvider = nowProvider
    }

    /// The owner PID this manager stamps on locks it writes.
    public var currentOwnerPID: Int32 { pidProvider() }

    public static func defaultIsProcessAlive(_ pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        if pid == getpid() { return true }
        if kill(pid, 0) == 0 { return true }
        if errno == EPERM { return true }
        return false
    }

    private func lockFile(for sessionId: String) -> URL {
        baseDirectory.appendingPathComponent("session-lock-\(sessionId).json")
    }

    /// `holderIsGone` lets the caller that issued the holder's agent id (for example the remote session
    /// coordinator) declare a holder departed even while its owning process is still alive.
    private func isStaleAgentLock(_ record: SessionLockRecord, holderIsGone: ((SessionLockRecord) -> Bool)? = nil) -> Bool {
        guard record.controlState == .agentLocked else { return false }
        if record.isExpired(at: nowProvider()) { return true }
        if let holderIsGone, holderIsGone(record) { return true }

        let currentPID = pidProvider()
        if let recordedPID = record.ownerPID {
            if !processAliveChecker(recordedPID) {
                return true
            }
            if recordedPID == currentPID,
               let recordedInstance = record.serverInstanceId,
               recordedInstance != serverInstanceId {
                return true
            }
            return false
        }

        // Legacy lock record without ownerPID from an earlier process launch: reclaim if serverInstanceId differs.
        if record.serverInstanceId != serverInstanceId {
            return true
        }
        return false
    }

    // MARK: - Lock Status & Inspection

    public func getStatus(sessionId: String) throws -> SessionLockRecord {
        lock.lock()
        defer { lock.unlock() }
        // Read-only fallback when the guard is unavailable: report, but never clear on disk unguarded.
        let guardFD = try? takeGuard(createDirectory: false)
        defer { if let guardFD { closeGuard(guardFD) } }

        let file = lockFile(for: sessionId)
        guard FileManager.default.fileExists(atPath: file.path) else {
            return SessionLockRecord(sessionId: sessionId, controlState: .available)
        }

        let data = try Data(contentsOf: file)
        let record = try JSONDecoder().decode(SessionLockRecord.self, from: data)

        if isStaleAgentLock(record) {
            let cleared = SessionLockRecord(
                sessionId: sessionId,
                controlState: .available,
                lastVerifiedCheckpoint: record.lastVerifiedCheckpoint
            )
            if guardFD != nil { try? storeReleasedUnlocked(cleared, sessionId: sessionId) }
            return cleared
        }
        return record
    }

    // MARK: - Agent Session Lock

    public func acquireLock(
        sessionId: String,
        agentId: String,
        ttl: TimeInterval? = nil,
        holderIsGone: ((SessionLockRecord) -> Bool)? = nil
    ) throws -> SessionLockRecord {
        lock.lock()
        defer { lock.unlock() }
        let guardFD = try takeGuard(createDirectory: true)
        defer { closeGuard(guardFD) }

        let current = try? readUnlocked(sessionId: sessionId)
        if let cur = current {
            if cur.controlState == .humanTakeover {
                throw ServiceError.humanTakeoverActive(
                    sessionId: sessionId,
                    reason: cur.takeoverReason ?? "Operator in manual control."
                )
            }
            if cur.controlState == .agentLocked && cur.lockedBy != agentId
                && !isStaleAgentLock(cur, holderIsGone: holderIsGone) {
                throw ServiceError.actionExecutionFailed(
                    action: "session-lock",
                    reason: "Session '\(sessionId)' is locked by '\(cur.lockedBy ?? "unknown")'. Wait for that lock to expire, or retry as that same caller."
                )
            }
        }

        let now = nowProvider()
        let effectiveTTL = ttl ?? defaultTTL
        let updated = SessionLockRecord(
            sessionId: sessionId,
            controlState: .agentLocked,
            lockedBy: agentId,
            lockedAt: now,
            expiresAt: now + effectiveTTL,
            ownerPID: pidProvider(),
            serverInstanceId: serverInstanceId,
            takeoverReason: nil,
            takeoverAt: nil,
            lastVerifiedCheckpoint: current?.lastVerifiedCheckpoint
        )

        try writeUnlocked(updated, sessionId: sessionId)
        return updated
    }

    public func releaseLock(sessionId: String, agentId: String) throws -> SessionLockRecord {
        lock.lock()
        defer { lock.unlock() }
        let guardFD = try takeGuard(createDirectory: false)
        defer { closeGuard(guardFD) }

        guard let cur = try? readUnlocked(sessionId: sessionId) else {
            return SessionLockRecord(sessionId: sessionId, controlState: .available)
        }

        if cur.controlState == .agentLocked && (cur.lockedBy == agentId || isStaleAgentLock(cur)) {
            let updated = SessionLockRecord(
                sessionId: sessionId,
                controlState: .available,
                lastVerifiedCheckpoint: cur.lastVerifiedCheckpoint
            )
            try storeReleasedUnlocked(updated, sessionId: sessionId)
            return updated
        }
        return cur
    }

    // MARK: - Human Takeover Handshake

    public func initiateTakeover(sessionId: String, operatorId: String, reason: String?) throws -> SessionLockRecord {
        lock.lock()
        defer { lock.unlock() }
        let guardFD = try takeGuard(createDirectory: true)
        defer { closeGuard(guardFD) }

        let now = Date().timeIntervalSince1970
        let record = SessionLockRecord(
            sessionId: sessionId,
            controlState: .humanTakeover,
            lockedBy: operatorId,
            lockedAt: now,
            expiresAt: nil, // Human takeover persists until explicit release
            ownerPID: pidProvider(),
            serverInstanceId: serverInstanceId,
            takeoverReason: reason ?? "Human operator initiated manual control.",
            takeoverAt: now,
            lastVerifiedCheckpoint: nil
        )

        try writeUnlocked(record, sessionId: sessionId)
        return record
    }

    public func releaseTakeover(sessionId: String, checkpoint: String? = nil) throws -> SessionLockRecord {
        lock.lock()
        defer { lock.unlock() }
        let guardFD = try takeGuard(createDirectory: true)
        defer { closeGuard(guardFD) }

        let record = SessionLockRecord(
            sessionId: sessionId,
            controlState: .available,
            lockedBy: nil,
            lockedAt: nil,
            expiresAt: nil,
            ownerPID: nil,
            serverInstanceId: nil,
            takeoverReason: nil,
            takeoverAt: nil,
            lastVerifiedCheckpoint: checkpoint
        )

        try writeUnlocked(record, sessionId: sessionId)
        return record
    }

    // MARK: - Lock File Sweep

    /// Deletes leftover lock files in `baseDirectory` only: regular files owned by this user, named
    /// `session-lock-<id>.json`, whose decoded record names that same id and is either released with no
    /// checkpoint or an agent lock whose holder is gone or expired. Human takeovers, live locks, released
    /// records carrying a checkpoint, unreadable files and every other file are left untouched.
    /// The sweep refuses to run unless `baseDirectory` is a real directory (not a symlink, and with no
    /// symlink in its path except root-owned system links such as /tmp or /var) owned by this user with
    /// mode 0700. All reads and unlinks are relative to that opened directory, under the guard.
    @discardableResult
    public func sweepStaleLockFiles(holderIsGone: ((SessionLockRecord) -> Bool)? = nil) -> Int {
        lock.lock()
        defer { lock.unlock() }

        guard let dirFD = openValidatedBaseDirectory() else { return 0 }
        defer { close(dirFD) }
        let guardFD = openat(dirFD, Self.guardFileName, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
        guard guardFD >= 0 else { return 0 }
        defer { closeGuard(guardFD) }
        var rc = flock(guardFD, LOCK_EX)
        while rc != 0 && errno == EINTR { rc = flock(guardFD, LOCK_EX) }
        guard rc == 0 else { return 0 }  // Fail closed: never delete without the guard.

        var removed = 0
        for name in Self.directoryEntries(dirFD)
        where name.hasPrefix(Self.lockFilePrefix) && name.hasSuffix(Self.lockFileSuffix) {
            let sessionId = String(name.dropFirst(Self.lockFilePrefix.count).dropLast(Self.lockFileSuffix.count))
            guard !sessionId.isEmpty,
                  let first = Self.readOwnedRegularFile(dirFD, name),
                  let record = try? JSONDecoder().decode(SessionLockRecord.self, from: first.data),
                  record.sessionId == sessionId else { continue }

            let releasedLeftover = record.controlState == .available && record.lastVerifiedCheckpoint == nil
            let staleAgent = isStaleAgentLock(record, holderIsGone: holderIsGone)
                && record.lastVerifiedCheckpoint == nil
            guard releasedLeftover || staleAgent else { continue }
            // Re-verify the exact file (same inode, same bytes) before unlinking it.
            guard let again = Self.readOwnedRegularFile(dirFD, name),
                  again.inode == first.inode, again.device == first.device, again.data == first.data else { continue }
            sweepBeforeRemoveHookForTesting?(name)
            if unlinkat(dirFD, name, 0) == 0 { removed += 1 }
        }
        return removed
    }

    private func openValidatedBaseDirectory() -> Int32? {
        let path = baseDirectory.standardizedFileURL.path
        guard path.hasPrefix("/") else { return nil }
        // Every ancestor that is a symlink must be root-owned (system links like /tmp, /var).
        var prefix = ""
        let components = path.split(separator: "/").map(String.init)
        for (index, component) in components.enumerated() {
            prefix += "/" + component
            var info = stat()
            guard lstat(prefix, &info) == 0 else { return nil }
            let isLink = (info.st_mode & S_IFMT) == S_IFLNK
            if index == components.count - 1 {
                guard !isLink, (info.st_mode & S_IFMT) == S_IFDIR else { return nil }
            } else if isLink && info.st_uid != 0 {
                return nil
            }
        }
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        var dirInfo = stat()
        guard fstat(fd, &dirInfo) == 0,
              (dirInfo.st_mode & S_IFMT) == S_IFDIR,
              dirInfo.st_uid == getuid(),
              (dirInfo.st_mode & 0o077) == 0 else {
            close(fd)
            return nil
        }
        return fd
    }

    private static func directoryEntries(_ dirFD: Int32) -> [String] {
        let dupFD = dup(dirFD)
        guard dupFD >= 0, let dir = fdopendir(dupFD) else {
            if dupFD >= 0 { close(dupFD) }
            return []
        }
        defer { closedir(dir) }
        var names: [String] = []
        while let entry = readdir(dir) {
            var raw = entry.pointee.d_name
            let capacity = MemoryLayout.size(ofValue: raw)
            let name = withUnsafePointer(to: &raw) {
                $0.withMemoryRebound(to: CChar.self, capacity: capacity) { String(cString: $0) }
            }
            if name != "." && name != ".." { names.append(name) }
        }
        return names
    }

    private static func readOwnedRegularFile(_ dirFD: Int32, _ name: String) -> (data: Data, inode: UInt64, device: Int64)? {
        let fd = openat(dirFD, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0,
              (info.st_mode & S_IFMT) == S_IFREG,
              info.st_uid == getuid(),
              info.st_size >= 0, info.st_size <= 1 << 20 else { return nil }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = read(fd, &buffer, buffer.count)
            if count < 0 { return nil }
            if count == 0 { break }
            data.append(buffer, count: count)
        }
        return (data, UInt64(info.st_ino), Int64(info.st_dev))
    }

    // MARK: - Cross-Process Guard

    /// Error code carried in the refusal when the cross-process guard cannot be taken.
    public static let guardUnavailableCode = "ERR_SESSION_LOCK_GUARD_UNAVAILABLE"

    /// Opens and exclusively locks the guard file. Returns -1 only when the directory does not exist and is
    /// not being created (there is no lock file to protect). Fails closed: if the guard cannot be opened or
    /// locked it throws `storageIOError` whose reason starts with `ERR_SESSION_LOCK_GUARD_UNAVAILABLE`.
    private func takeGuard(createDirectory: Bool) throws -> Int32 {
        let fm = FileManager.default
        if !fm.fileExists(atPath: baseDirectory.path) {
            guard createDirectory else { return -1 }
            do {
                try fm.createDirectory(at: baseDirectory, withIntermediateDirectories: true,
                                       attributes: [.posixPermissions: 0o700])
            } catch {
                throw Self.guardUnavailable("cannot create lock directory")
            }
        }
        let path = baseDirectory.appendingPathComponent(Self.guardFileName).path
        let fd = open(path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
        guard fd >= 0 else { throw Self.guardUnavailable("cannot open guard file (errno \(errno))") }
        var rc = flock(fd, LOCK_EX)
        while rc != 0 && errno == EINTR { rc = flock(fd, LOCK_EX) }
        guard rc == 0 else {
            let code = errno
            close(fd)
            throw Self.guardUnavailable("cannot lock guard file (errno \(code))")
        }
        return fd
    }

    private static func guardUnavailable(_ detail: String) -> ServiceError {
        .storageIOError(reason: "\(guardUnavailableCode): session lock guard unavailable, \(detail); refusing to change locks unguarded.")
    }

    private func closeGuard(_ fd: Int32) {
        guard fd >= 0 else { return }
        _ = flock(fd, LOCK_UN)
        close(fd)
    }

    // MARK: - File I/O Helpers

    /// A released record with no checkpoint carries no information, so its file is removed instead of
    /// rewritten; otherwise per-session lock scopes leave one file behind per session forever.
    private func storeReleasedUnlocked(_ record: SessionLockRecord, sessionId: String) throws {
        if record.controlState == .available && record.lastVerifiedCheckpoint == nil {
            let file = lockFile(for: sessionId)
            if FileManager.default.fileExists(atPath: file.path) {
                try FileManager.default.removeItem(at: file)
            }
            return
        }
        try writeUnlocked(record, sessionId: sessionId)
    }

    private func readUnlocked(sessionId: String) throws -> SessionLockRecord {
        let file = lockFile(for: sessionId)
        let data = try Data(contentsOf: file)
        return try JSONDecoder().decode(SessionLockRecord.self, from: data)
    }

    private func writeUnlocked(_ record: SessionLockRecord, sessionId: String) throws {
        if !FileManager.default.fileExists(atPath: baseDirectory.path) {
            try FileManager.default.createDirectory(
                at: baseDirectory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        let file = lockFile(for: sessionId)
        let data = try JSONEncoder().encode(record)
        try data.write(to: file, options: .atomic)
        chmod(file.path, 0o600)
    }
}
