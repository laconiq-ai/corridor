import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// MARK: - ReferenceStore Configuration

/// Configuration for ReferenceStore storage boundaries and retention policies.
public struct ReferenceStoreConfiguration: Sendable, Equatable {
    public let baseDirectory: URL
    public let maxLocatorsPerSession: Int
    public let defaultTTL: TimeInterval

    public static let `default` = ReferenceStoreConfiguration(
        baseDirectory: defaultStorageDirectory(),
        maxLocatorsPerSession: 500,
        defaultTTL: CorridorIdentity.expiryWindow // 15 minutes, same window as approval tickets
    )

    public init(
        baseDirectory: URL? = nil,
        maxLocatorsPerSession: Int = 500,
        defaultTTL: TimeInterval = CorridorIdentity.expiryWindow
    ) {
        self.baseDirectory = baseDirectory ?? Self.defaultStorageDirectory()
        self.maxLocatorsPerSession = max(1, min(maxLocatorsPerSession, 1000))
        self.defaultTTL = max(0.0, defaultTTL)
    }

    public static func defaultStorageDirectory() -> URL {
        let uid = getuid()
        return CorridorIdentity.storageDirectoryURL(uid: uid)
    }
}

// MARK: - ReferenceStore Errors

public enum ReferenceStoreError: Error, LocalizedError, Equatable, Sendable {
    case invalidSessionId(String, reason: String)
    case insecureDirectoryOwner(expectedUid: UInt32, actualUid: UInt32)
    case insecureDirectoryPermissions(mode: UInt16)
    case insecureDirectoryType(reason: String)
    case insecureFileOwner(expectedUid: UInt32, actualUid: UInt32)
    case insecureFilePermissions(mode: UInt16)
    case insecureFileType(reason: String)
    case sessionExpired(sessionId: String, expiredAt: Double)
    case sessionNotFound(sessionId: String)
    case locatorExpired(refId: String, expiredAt: Double)
    case locatorNotFound(refId: String, sessionId: String?)
    case capacityExceeded(maxAllowed: Int, requested: Int)
    case storageIOError(reason: String)
    case serializationError(reason: String)

    public var errorDescription: String? {
        switch self {
        case .invalidSessionId(let id, let reason):
            return "Invalid session ID '\(id)': \(reason)"
        case .insecureDirectoryOwner(let expected, let actual):
            return "Insecure storage directory: expected UID \(expected), got \(actual)."
        case .insecureDirectoryPermissions(let mode):
            return String(format: "Insecure storage directory permissions: 0o%04o (expected 0700).", mode)
        case .insecureDirectoryType(let reason):
            return "Insecure storage directory: \(reason)"
        case .insecureFileOwner(let expected, let actual):
            return "Insecure session file: expected UID \(expected), got \(actual)."
        case .insecureFilePermissions(let mode):
            return String(format: "Insecure session file permissions: 0o%04o (expected 0600).", mode)
        case .insecureFileType(let reason):
            return "Insecure session file: \(reason)"
        case .sessionExpired(let id, let expiredAt):
            return "Session '\(id)' expired at \(expiredAt). Sessions last 15 minutes. Capture a fresh snapshot, then retry."
        case .sessionNotFound(let id):
            return "Session '\(id)' not found. Capture a snapshot in that session, then retry."
        case .locatorExpired(let refId, let expiredAt):
            return "Locator '\(refId)' expired at \(expiredAt). Locators last 15 minutes, the same window as approval tickets. Capture a fresh snapshot, then retry."
        case .locatorNotFound(let refId, let session):
            return "Locator '\(refId)' not found in session '\(session ?? "default")'. Capture a fresh snapshot, then retry."
        case .capacityExceeded(let max, let requested):
            return "Session locator capacity exceeded: max \(max), requested \(requested)."
        case .storageIOError(let reason):
            return "Storage I/O error: \(reason)"
        case .serializationError(let reason):
            return "Session serialization failed: \(reason)"
        }
    }
}

// MARK: - Persistent Session Container

/// Persistent session container holding bounded locators.
/// NOTE: Zero raw UI trees are stored. Only structural ElementLocator records.
public struct SessionRecord: Codable, Equatable, Sendable {
    public let sessionId: String
    public let createdAt: Double
    public var updatedAt: Double
    public var expiresAt: Double
    public var appPid: Int32?
    public var bundleId: String?
    /// Bounded locator dictionary keyed by refId (max 500)
    public var locators: [String: ElementLocator]

    public init(
        sessionId: String,
        createdAt: Double = Date().timeIntervalSince1970,
        updatedAt: Double = Date().timeIntervalSince1970,
        expiresAt: Double = Date().timeIntervalSince1970 + CorridorIdentity.expiryWindow,
        appPid: Int32? = nil,
        bundleId: String? = nil,
        locators: [String: ElementLocator] = [:]
    ) {
        self.sessionId = sessionId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.expiresAt = expiresAt
        self.appPid = appPid
        self.bundleId = bundleId
        self.locators = locators
    }

    public var isExpired: Bool {
        Date().timeIntervalSince1970 > expiresAt
    }
}

// MARK: - ReferenceStore Implementation

/// ReferenceStore manages persistence of ElementLocator instances across CLI invocations
/// and broker child process restarts with strict POSIX permissions and bounded capacity.
public final class ReferenceStore: Sendable {
    public let configuration: ReferenceStoreConfiguration
    private let internalLock = NSLock()

    public init(configuration: ReferenceStoreConfiguration = .default) {
        self.configuration = configuration
    }

    // MARK: - Session Validation

    public static func validateSessionId(_ sessionId: String) throws {
        guard !sessionId.isEmpty else {
            throw ReferenceStoreError.invalidSessionId(sessionId, reason: "Session ID cannot be empty.")
        }
        guard sessionId.count <= 64 else {
            throw ReferenceStoreError.invalidSessionId(sessionId, reason: "Session ID exceeds maximum length of 64 characters.")
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        if sessionId.rangeOfCharacter(from: allowed.inverted) != nil {
            throw ReferenceStoreError.invalidSessionId(sessionId, reason: "Session ID contains illegal characters (only alphanumeric, '-' and '_' allowed).")
        }
    }

    // MARK: - Public Storage APIs

    /// Saves locators into a persistent session. Enforces max 500 locators and the 15-minute TTL.
    @discardableResult
    public func save(
        locators: [ElementLocator],
        sessionId: String = "default",
        appPid: Int32? = nil,
        bundleId: String? = nil
    ) throws -> SessionRecord {
        try Self.validateSessionId(sessionId)
        internalLock.lock()
        defer { internalLock.unlock() }

        try ensureStorageDirectoryExists()

        let now = Date().timeIntervalSince1970
        let sessionFile = sessionFileURL(for: sessionId)

        var existingRecord: SessionRecord? = nil
        if FileManager.default.fileExists(atPath: sessionFile.path) {
            existingRecord = try? readSessionRecord(from: sessionFile)
            if let existing = existingRecord, existing.isExpired {
                existingRecord = nil
            }
        }

        var mergedLocators = existingRecord?.locators ?? [:]
        for loc in locators {
            mergedLocators[loc.refId] = loc
        }

        // 1. Purge expired locators
        mergedLocators = mergedLocators.filter { !$0.value.isExpired }

        // 2. Enforce bounded capacity: max 500 locators (FIFO eviction)
        if mergedLocators.count > configuration.maxLocatorsPerSession {
            let sorted = mergedLocators.values.sorted { $0.createdAt < $1.createdAt }
            let excess = mergedLocators.count - configuration.maxLocatorsPerSession
            let keysToEvict = sorted.prefix(excess).map { $0.refId }
            for key in keysToEvict {
                mergedLocators.removeValue(forKey: key)
            }
        }

        let record = SessionRecord(
            sessionId: sessionId,
            createdAt: existingRecord?.createdAt ?? now,
            updatedAt: now,
            expiresAt: now + configuration.defaultTTL,
            appPid: appPid ?? existingRecord?.appPid,
            bundleId: bundleId ?? existingRecord?.bundleId,
            locators: mergedLocators
        )

        try writeSessionRecordAtomic(record, to: sessionFile)
        return record
    }

    /// Resolves an ElementLocator by refId across sessions or in a specific session.
    public func getLocator(refId: String, sessionId: String? = nil) throws -> ElementLocator? {
        internalLock.lock()
        defer { internalLock.unlock() }

        // 1. Explicit session lookup
        if let explicitSessionId = sessionId {
            try Self.validateSessionId(explicitSessionId)
            let session = try loadSessionUnlocked(sessionId: explicitSessionId)
            guard let locator = session.locators[refId] else {
                return nil
            }
            if locator.isExpired {
                throw ReferenceStoreError.locatorExpired(refId: refId, expiredAt: locator.expiresAt)
            }
            return locator
        }

        // 2. Extract session from refId if formatted as @s<snapId>:e<index>
        if let extractedId = extractSessionId(from: refId) {
            if let session = try? loadSessionUnlocked(sessionId: extractedId) {
                if let locator = session.locators[refId] {
                    if locator.isExpired {
                        throw ReferenceStoreError.locatorExpired(refId: refId, expiredAt: locator.expiresAt)
                    }
                    return locator
                }
            }
        }

        // 3. Fallback to default session
        if let defaultSession = try? loadSessionUnlocked(sessionId: "default") {
            if let locator = defaultSession.locators[refId] {
                if locator.isExpired {
                    throw ReferenceStoreError.locatorExpired(refId: refId, expiredAt: locator.expiresAt)
                }
                return locator
            }
        }

        // 4. Scan active unexpired sessions
        let activeSessions = (try? listActiveSessionsUnlocked()) ?? []
        for sId in activeSessions {
            if let session = try? loadSessionUnlocked(sessionId: sId), let locator = session.locators[refId] {
                if locator.isExpired {
                    throw ReferenceStoreError.locatorExpired(refId: refId, expiredAt: locator.expiresAt)
                }
                return locator
            }
        }

        return nil
    }

    /// Keeps one locator, and its session file, alive at least until `expiresAt`.
    /// Approval tickets call this so a human can approve and the same process can retry.
    public func extendLocatorLifetime(refId: String, sessionId: String, until expiresAt: Double) throws {
        try Self.validateSessionId(sessionId)
        internalLock.lock()
        defer { internalLock.unlock() }

        var record = try loadSessionUnlocked(sessionId: sessionId)
        guard let existing = record.locators[refId] else {
            throw ReferenceStoreError.locatorNotFound(refId: refId, sessionId: sessionId)
        }
        let heldUntil = max(existing.expiresAt, expiresAt)
        record.locators[refId] = existing.withExpiresAt(heldUntil)
        if heldUntil > record.expiresAt {
            record.expiresAt = heldUntil
        }
        record.updatedAt = Date().timeIntervalSince1970
        try writeSessionRecordAtomic(record, to: sessionFileURL(for: sessionId))
    }

    /// Loads a session record, validating owner, permissions, and TTL.
    public func loadSession(sessionId: String) throws -> SessionRecord {
        internalLock.lock()
        defer { internalLock.unlock() }
        return try loadSessionUnlocked(sessionId: sessionId)
    }

    private func loadSessionUnlocked(sessionId: String) throws -> SessionRecord {
        try Self.validateSessionId(sessionId)
        try ensureStorageDirectoryExists()

        let fileURL = sessionFileURL(for: sessionId)
        let record = try readSessionRecord(from: fileURL)

        if record.isExpired {
            try? FileManager.default.removeItem(at: fileURL)
            throw ReferenceStoreError.sessionExpired(sessionId: sessionId, expiredAt: record.expiresAt)
        }

        return record
    }

    /// Deletes a session file.
    public func deleteSession(sessionId: String) throws {
        try Self.validateSessionId(sessionId)
        internalLock.lock()
        defer { internalLock.unlock() }

        let fileURL = sessionFileURL(for: sessionId)
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
    }

    /// Sweeps and deletes all expired session files from disk. Returns count of deleted files.
    public func sweepExpiredSessions() throws -> Int {
        internalLock.lock()
        defer { internalLock.unlock() }

        try ensureStorageDirectoryExists()
        let dirURL = configuration.baseDirectory
        let files = (try? FileManager.default.contentsOfDirectory(at: dirURL, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []

        var sweptCount = 0
        let now = Date().timeIntervalSince1970

        for file in files {
            let filename = file.lastPathComponent
            guard filename.hasPrefix("session-") && filename.hasSuffix(".json") else {
                continue
            }

            if let record = try? readSessionRecord(from: file) {
                if record.isExpired || record.locators.values.allSatisfy({ $0.isExpired }) {
                    try? FileManager.default.removeItem(at: file)
                    sweptCount += 1
                }
            } else {
                // If corrupted, remove if older than defaultTTL
                if let attrs = try? FileManager.default.attributesOfItem(atPath: file.path),
                   let modDate = attrs[.modificationDate] as? Date,
                   now - modDate.timeIntervalSince1970 > configuration.defaultTTL {
                    try? FileManager.default.removeItem(at: file)
                    sweptCount += 1
                }
            }
        }
        return sweptCount
    }

    /// Lists active session IDs.
    public func listActiveSessions() throws -> [String] {
        internalLock.lock()
        defer { internalLock.unlock() }
        return try listActiveSessionsUnlocked()
    }

    private func listActiveSessionsUnlocked() throws -> [String] {
        try ensureStorageDirectoryExists()
        let dirURL = configuration.baseDirectory
        let files = (try? FileManager.default.contentsOfDirectory(at: dirURL, includingPropertiesForKeys: nil)) ?? []

        var active: [String] = []
        for file in files {
            let name = file.lastPathComponent
            if name.hasPrefix("session-") && name.hasSuffix(".json") {
                let stripped = String(name.dropFirst("session-".count).dropLast(".json".count))
                if let record = try? readSessionRecord(from: file), !record.isExpired {
                    active.append(stripped)
                }
            }
        }
        return active.sorted()
    }

    /// Clears all session files (for hermetic test teardown).
    public func clearAllSessions() throws {
        internalLock.lock()
        defer { internalLock.unlock() }

        let dirURL = configuration.baseDirectory
        guard FileManager.default.fileExists(atPath: dirURL.path) else { return }
        let files = (try? FileManager.default.contentsOfDirectory(at: dirURL, includingPropertiesForKeys: nil)) ?? []
        for file in files {
            if file.lastPathComponent.hasPrefix("session-") {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    // MARK: - POSIX Storage Internals

    public func sessionFileURL(for sessionId: String) -> URL {
        configuration.baseDirectory.appendingPathComponent("session-\(sessionId).json")
    }

    private func extractSessionId(from refId: String) -> String? {
        var str = refId
        if str.hasPrefix("@") { str = String(str.dropFirst()) }
        guard let colonIdx = str.firstIndex(of: ":") else { return nil }
        let sessionPart = String(str[..<colonIdx])
        guard !sessionPart.isEmpty else { return nil }
        return (try? Self.validateSessionId(sessionPart)) != nil ? sessionPart : nil
    }

    private func ensureStorageDirectoryExists() throws {
        let dirPath = configuration.baseDirectory.path
        var statBuf = stat()
        let statResult = lstat(dirPath, &statBuf)

        if statResult == 0 {
            // 1. Verify not a symlink
            if (statBuf.st_mode & S_IFMT) == S_IFLNK {
                throw ReferenceStoreError.insecureDirectoryType(reason: "Storage directory path is a symbolic link: \(dirPath)")
            }
            guard (statBuf.st_mode & S_IFMT) == S_IFDIR else {
                throw ReferenceStoreError.insecureDirectoryType(reason: "Storage path is not a directory: \(dirPath)")
            }

            // 2. Verify owner UID matches getuid()
            let currentUid = getuid()
            guard statBuf.st_uid == currentUid else {
                throw ReferenceStoreError.insecureDirectoryOwner(expectedUid: currentUid, actualUid: statBuf.st_uid)
            }

            // 3. Enforce 0700 permissions
            let currentMode = UInt16(statBuf.st_mode & 0o777)
            if currentMode != 0o700 {
                if chmod(dirPath, 0o700) != 0 {
                    throw ReferenceStoreError.insecureDirectoryPermissions(mode: currentMode)
                }
            }
        } else {
            // Create directory with 0700
            if mkdir(dirPath, 0o700) != 0 {
                if errno == EEXIST {
                    return try ensureStorageDirectoryExists()
                }
                throw ReferenceStoreError.storageIOError(reason: "Failed to create storage directory '\(dirPath)': errno \(errno)")
            }
            chmod(dirPath, 0o700)

            var verifyStat = stat()
            guard lstat(dirPath, &verifyStat) == 0 else {
                throw ReferenceStoreError.storageIOError(reason: "Failed to stat newly created directory: \(dirPath)")
            }
            guard verifyStat.st_uid == getuid() else {
                throw ReferenceStoreError.insecureDirectoryOwner(expectedUid: getuid(), actualUid: verifyStat.st_uid)
            }
        }
    }

    private func writeSessionRecordAtomic(_ record: SessionRecord, to fileURL: URL) throws {
        try ensureStorageDirectoryExists()

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data: Data
        do {
            data = try encoder.encode(record)
        } catch {
            throw ReferenceStoreError.serializationError(reason: error.localizedDescription)
        }

        let finalPath = fileURL.path
        let tempPath = "\(finalPath).tmp.\(UUID().uuidString)"

        let fd = open(tempPath, O_CREAT | O_WRONLY | O_EXCL, 0o600)
        guard fd >= 0 else {
            throw ReferenceStoreError.storageIOError(reason: "Failed to create temp session file '\(tempPath)': errno \(errno)")
        }

        fchmod(fd, 0o600)

        var fdStat = stat()
        if fstat(fd, &fdStat) == 0 {
            let currentUid = getuid()
            guard fdStat.st_uid == currentUid else {
                close(fd)
                unlink(tempPath)
                throw ReferenceStoreError.insecureFileOwner(expectedUid: currentUid, actualUid: fdStat.st_uid)
            }
        }

        let writeResult = data.withUnsafeBytes { rawBuffer in
            write(fd, rawBuffer.baseAddress, rawBuffer.count)
        }
        guard writeResult == data.count else {
            close(fd)
            unlink(tempPath)
            throw ReferenceStoreError.storageIOError(reason: "Failed to write complete data to '\(tempPath)': errno \(errno)")
        }

        fsync(fd)
        close(fd)

        if rename(tempPath, finalPath) != 0 {
            unlink(tempPath)
            throw ReferenceStoreError.storageIOError(reason: "Failed to atomically replace session file: errno \(errno)")
        }

        var finalStat = stat()
        if lstat(finalPath, &finalStat) == 0 {
            let mode = UInt16(finalStat.st_mode & 0o777)
            if mode != 0o600 {
                chmod(finalPath, 0o600)
            }
        }
    }

    private func readSessionRecord(from fileURL: URL) throws -> SessionRecord {
        let filePath = fileURL.path
        var statBuf = stat()
        guard lstat(filePath, &statBuf) == 0 else {
            throw ReferenceStoreError.sessionNotFound(sessionId: fileURL.deletingPathExtension().lastPathComponent)
        }

        if (statBuf.st_mode & S_IFMT) == S_IFLNK {
            throw ReferenceStoreError.insecureFileType(reason: "Session file is a symbolic link: \(filePath)")
        }
        guard (statBuf.st_mode & S_IFMT) == S_IFREG else {
            throw ReferenceStoreError.insecureFileType(reason: "Session path is not a regular file: \(filePath)")
        }

        let currentUid = getuid()
        guard statBuf.st_uid == currentUid else {
            throw ReferenceStoreError.insecureFileOwner(expectedUid: currentUid, actualUid: statBuf.st_uid)
        }

        let mode = UInt16(statBuf.st_mode & 0o777)
        if (mode & 0o077) != 0 {
            if chmod(filePath, 0o600) != 0 {
                throw ReferenceStoreError.insecureFilePermissions(mode: mode)
            }
        }

        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            throw ReferenceStoreError.storageIOError(reason: error.localizedDescription)
        }

        let decoder = JSONDecoder()
        let record: SessionRecord
        do {
            record = try decoder.decode(SessionRecord.self, from: data)
        } catch {
            try? FileManager.default.removeItem(at: fileURL)
            throw ReferenceStoreError.serializationError(reason: "Corrupted session record at \(filePath): \(error.localizedDescription)")
        }

        return record
    }
}
