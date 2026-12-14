import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// MARK: - Two-Drawer Architecture: Drawer B (Non-Authoritative Workspace Memory Store)

public enum WorkspaceMemoryErrorCode: String, Codable, Equatable, Sendable {
    case secretRejected = "ERR_MEMORY_SECRET_REJECTED"
    case invalidMemoryInput = "ERR_MEMORY_INVALID_INPUT"
    case capacityExceeded = "ERR_MEMORY_CAPACITY_EXCEEDED"
    case corruptStore = "ERR_MEMORY_CORRUPT_STORE"
}

public struct WorkspaceMemoryError: Error, LocalizedError, Equatable, Sendable {
    public let code: WorkspaceMemoryErrorCode
    public let ruleId: String
    public let reason: String

    public init(code: WorkspaceMemoryErrorCode, ruleId: String, reason: String) {
        self.code = code
        self.ruleId = ruleId
        self.reason = reason
    }

    public var errorDescription: String? { "\(code.rawValue) (\(ruleId)): \(reason)" }
}

public struct WorkspaceMemoryEntry: Codable, Equatable, Sendable {
    public let key: String
    public let value: String
    public let tags: [String]
    public let workspaceScope: String
    public let authoritative: Bool
    public let updatedBy: String
    public let updatedAt: Double

    public init(
        key: String,
        value: String,
        tags: [String] = [],
        workspaceScope: String,
        updatedBy: String,
        updatedAt: Double = Date().timeIntervalSince1970
    ) {
        self.key = key
        self.value = value
        self.tags = tags
        self.workspaceScope = workspaceScope
        self.authoritative = false
        self.updatedBy = updatedBy
        self.updatedAt = updatedAt
    }
}

/// Enforces `KEY-1` (`LACONIQ_WORKING_RULES.md` Section 2): zero secret names or secret value shapes
/// may ever be persisted in Workspace Memory. Never echoes rejected values in error strings.
public enum WorkspaceMemorySecretGuard {
    private static let forbiddenKeySubstrings: [String] = [
        "secret", "token", "pass", "key", "dsn", "database_url",
        "credential", "private", "cookie", "bearer", "mnemonic"
    ]

    private static let forbiddenValuePrefixes: [String] = [
        "sk-", "sk_live_", "pk_live_", "rk_live_", "lcq_", "lac_live_", "lac_tok_",
        "ghp_", "gho_", "ghu_", "ghs_", "github_pat_", "xoxb-", "xoxp-", "xoxa-",
        "aiza", "akia", "asia"
    ]

    public static func validate(key: String, value: String) throws {
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty, trimmedKey.count <= 96, !trimmedKey.utf8.contains(0) else {
            throw WorkspaceMemoryError(
                code: .invalidMemoryInput,
                ruleId: "key_bounds",
                reason: "Memory key must be 1..96 UTF-8 characters."
            )
        }
        let allowedKeyChars = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-/"))
        if trimmedKey.rangeOfCharacter(from: allowedKeyChars.inverted) != nil {
            throw WorkspaceMemoryError(
                code: .invalidMemoryInput,
                ruleId: "key_charset",
                reason: "Memory key may only contain letters, digits, '.', '_', '-', or '/'."
            )
        }

        let lowerKey = trimmedKey.lowercased()
        for banned in forbiddenKeySubstrings where lowerKey.contains(banned) {
            throw WorkspaceMemoryError(
                code: .secretRejected,
                ruleId: "key1_forbidden_key_name:\(banned)",
                reason: "KEY-1 guard refused memory key '\(trimmedKey)' because its name contains credential-sensitive term '\(banned)'. Use a benign setup name such as 'python_path' or 'test_cmd'."
            )
        }

        let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedValue.isEmpty, value.utf8.count <= WorkspaceMemoryStore.maxValueBytes, !value.utf8.contains(0) else {
            throw WorkspaceMemoryError(
                code: .invalidMemoryInput,
                ruleId: "value_bounds",
                reason: "Memory value must be non-empty and at most \(WorkspaceMemoryStore.maxValueBytes) bytes."
            )
        }

        let lowerValue = trimmedValue.lowercased()
        if lowerValue.contains("-----begin") || lowerValue.contains("private key-----") {
            throw WorkspaceMemoryError(
                code: .secretRejected,
                ruleId: "key1_pem_block",
                reason: "KEY-1 guard refused value matching a PEM certificate or private key header."
            )
        }
        if lowerValue.contains("authorization: bearer ") || lowerValue.hasPrefix("bearer ") || lowerValue.hasPrefix("basic ") {
            throw WorkspaceMemoryError(
                code: .secretRejected,
                ruleId: "key1_auth_header",
                reason: "KEY-1 guard refused value matching an HTTP Authorization header."
            )
        }
        if Self.containsCredentialURL(lowerValue) {
            throw WorkspaceMemoryError(
                code: .secretRejected,
                ruleId: "key1_credential_dsn",
                reason: "KEY-1 guard refused value containing a URL/DSN with embedded credentials."
            )
        }

        // Tokenize whitespace/assignments and inspect individual tokens for API prefixes, JWTs, or high-entropy blobs
        let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "=\"',;()[]{}"))
        let tokens = trimmedValue.components(separatedBy: separators).filter { !$0.isEmpty }
        for tok in tokens {
            let lowTok = tok.lowercased()
            for pfx in forbiddenValuePrefixes where lowTok.hasPrefix(pfx) && lowTok.count >= pfx.count + 8 {
                throw WorkspaceMemoryError(
                    code: .secretRejected,
                    ruleId: "key1_token_prefix",
                    reason: "KEY-1 guard refused value containing a credential or API token prefix."
                )
            }
            if tok.hasPrefix("eyJ") && tok.split(separator: ".").count == 3 && tok.count >= 36 {
                throw WorkspaceMemoryError(
                    code: .secretRejected,
                    ruleId: "key1_jwt_shape",
                    reason: "KEY-1 guard refused value matching a three-part JWT token."
                )
            }
            // Allow file paths containing '/' or '\', but block opaque >=36-char high-entropy secret blobs
            if !tok.contains("/") && !tok.contains("\\") && tok.count >= 36 && Self.shannonEntropy(tok) >= 4.25 {
                throw WorkspaceMemoryError(
                    code: .secretRejected,
                    ruleId: "key1_high_entropy_blob",
                    reason: "KEY-1 guard refused value containing an opaque high-entropy secret-like token."
                )
            }
        }
    }

    private static let dbCredentialSchemes: Set<String> = [
        "postgres", "postgresql", "mongodb", "mongodb+srv", "redis", "rediss", "mysql", "amqp", "amqps"
    ]

    private static func containsCredentialURL(_ lower: String) -> Bool {
        let parts = lower.components(separatedBy: .whitespacesAndNewlines)
        for part in parts where part.contains("://") {
            let cleaned = part.trimmingCharacters(in: CharacterSet(charactersIn: "\"',;()[]{}"))
            guard let schemeRange = cleaned.range(of: "://") else { continue }
            let rawScheme = String(cleaned[..<schemeRange.lowerBound])
            let scheme = rawScheme.components(separatedBy: "=").last ?? rawScheme
            let afterScheme = cleaned[schemeRange.upperBound...]
            let authority = afterScheme.prefix { $0 != "/" && !$0.isWhitespace }
            guard let atIdx = authority.firstIndex(of: "@") else { continue }
            let userInfo = authority[..<atIdx]
            if userInfo.contains(":") || dbCredentialSchemes.contains(scheme) {
                return true
            }
        }
        return false
    }

    internal static func shannonEntropy(_ s: String) -> Double {
        let bytes = Array(s.utf8)
        guard !bytes.isEmpty else { return 0.0 }
        var counts: [UInt8: Int] = [:]
        for b in bytes { counts[b, default: 0] += 1 }
        let total = Double(bytes.count)
        var entropy = 0.0
        for c in counts.values {
            let p = Double(c) / total
            entropy -= p * (log(p) / log(2.0))
        }
        return entropy
    }
}

private struct StoredWorkspaceMemoryEnvelope: Codable {
    let schemaVersion: String
    let updatedAt: Double
    var entriesByScope: [String: [WorkspaceMemoryEntry]]
}

/// Non-authoritative per-workspace setup sticky-note store (`~/.laconiq/corridor/workspace-memory.json`).
/// Never grants filesystem, process, or UI permissions.
public final class WorkspaceMemoryStore: @unchecked Sendable {
    public static let schemaVersion = "corridor.memory.v1"
    public static let maxEntriesPerWorkspace = 64
    public static let maxValueBytes = 2048

    public let baseDirectory: URL
    private let fileURL: URL
    private let lockFileURL: URL
    private let lock = NSLock()

    public init(baseDirectory: URL? = nil) throws {
        let dir = baseDirectory ?? CorridorIdentity.persistentConfigDirectoryURL()
        self.baseDirectory = dir
        self.fileURL = dir.appendingPathComponent("workspace-memory.json", isDirectory: false)
        self.lockFileURL = dir.appendingPathComponent(".memory.lock", isDirectory: false)
        try POSIXFileLock.ensureSecureDirectory(dir)
    }

    private func withMemoryTransaction<T>(_ body: () throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        do {
            return try POSIXFileLock.withExclusiveLock(at: lockFileURL, body)
        } catch let mErr as WorkspaceMemoryError {
            throw mErr
        } catch {
            throw WorkspaceMemoryError(code: .corruptStore, ruleId: "lock_io", reason: error.localizedDescription)
        }
    }

    @discardableResult
    public func upsert(
        workspaceScope: String,
        key: String,
        value: String,
        tags: [String] = [],
        updatedBy: String = "mcp_agent",
        now: Double = Date().timeIntervalSince1970
    ) throws -> WorkspaceMemoryEntry {
        try WorkspaceMemorySecretGuard.validate(key: key, value: value)
        let cleanKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanScope = Self.normalizeScope(workspaceScope)
        let cleanTags = Array(tags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.prefix(8))

        return try withMemoryTransaction {
            var env = try loadVerifiedLocked()
            var list = env.entriesByScope[cleanScope] ?? []
            let entry = WorkspaceMemoryEntry(
                key: cleanKey,
                value: value.trimmingCharacters(in: .whitespacesAndNewlines),
                tags: cleanTags,
                workspaceScope: cleanScope,
                updatedBy: updatedBy,
                updatedAt: now
            )
            if let idx = list.firstIndex(where: { $0.key == cleanKey }) {
                list[idx] = entry
            } else {
                guard list.count < Self.maxEntriesPerWorkspace else {
                    throw WorkspaceMemoryError(
                        code: .capacityExceeded,
                        ruleId: "max_entries",
                        reason: "Workspace memory limit (\(Self.maxEntriesPerWorkspace) notes) reached for scope '\(cleanScope)'."
                    )
                }
                list.append(entry)
            }
            list.sort { $0.key < $1.key }
            env.entriesByScope[cleanScope] = list
            try saveLocked(StoredWorkspaceMemoryEnvelope(schemaVersion: Self.schemaVersion, updatedAt: now, entriesByScope: env.entriesByScope))
            return entry
        }
    }

    public func listVerified(workspaceScope: String? = nil, tag: String? = nil) throws -> [WorkspaceMemoryEntry] {
        let env = try withMemoryTransaction { try loadVerifiedLocked() }
        return Self.filterEntries(from: env, workspaceScope: workspaceScope, tag: tag)
    }

    public func list(workspaceScope: String? = nil, tag: String? = nil) -> [WorkspaceMemoryEntry] {
        (try? listVerified(workspaceScope: workspaceScope, tag: tag)) ?? []
    }

    private static func filterEntries(
        from env: StoredWorkspaceMemoryEnvelope,
        workspaceScope: String?,
        tag: String?
    ) -> [WorkspaceMemoryEntry] {
        let rawEntries: [WorkspaceMemoryEntry]
        if let scope = workspaceScope, !scope.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            rawEntries = env.entriesByScope[normalizeScope(scope)] ?? []
        } else {
            rawEntries = env.entriesByScope.values.flatMap { $0 }.sorted { $0.key < $1.key }
        }
        let entries = rawEntries.filter { (try? WorkspaceMemorySecretGuard.validate(key: $0.key, value: $0.value)) != nil }
        if let t = tag?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
            return entries.filter { $0.tags.contains { $0.caseInsensitiveCompare(t) == .orderedSame } }
        }
        return entries
    }

    @discardableResult
    public func delete(workspaceScope: String, key: String, now: Double = Date().timeIntervalSince1970) throws -> Bool {
        let cleanScope = Self.normalizeScope(workspaceScope)
        let cleanKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        return try withMemoryTransaction {
            var env = try loadVerifiedLocked()
            guard var list = env.entriesByScope[cleanScope] else { return false }
            let before = list.count
            list.removeAll { $0.key == cleanKey }
            guard list.count != before else { return false }
            env.entriesByScope[cleanScope] = list
            try saveLocked(StoredWorkspaceMemoryEnvelope(schemaVersion: Self.schemaVersion, updatedAt: now, entriesByScope: env.entriesByScope))
            return true
        }
    }

    private static func normalizeScope(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "global" else { return "global" }
        let expanded = CorridorIdentity.expandUserPath(trimmed)
        return POSIXFileLock.canonicalizePathPreservingMissingLeaf(expanded)
    }

    private func loadVerifiedLocked() throws -> StoredWorkspaceMemoryEnvelope {
        let path = POSIXFileLock.stripTrailingSlashes(fileURL.path)
        var st = stat()
        if lstat(path, &st) != 0 {
            if errno == ENOENT {
                return StoredWorkspaceMemoryEnvelope(schemaVersion: Self.schemaVersion, updatedAt: 0, entriesByScope: [:])
            }
            throw WorkspaceMemoryError(code: .corruptStore, ruleId: "stat_failed", reason: "Unable to inspect workspace-memory.json.")
        }
        #if canImport(Darwin) || canImport(Glibc)
        guard (st.st_mode & S_IFMT) == S_IFREG, st.st_uid == getuid() else {
            throw WorkspaceMemoryError(code: .corruptStore, ruleId: "symlink_or_uid", reason: "workspace-memory.json failed regular-file or UID check.")
        }
        #endif
        let rawData = (try? Data(contentsOf: fileURL)) ?? Data()
        if let env = try? JSONDecoder().decode(StoredWorkspaceMemoryEnvelope.self, from: rawData),
           env.schemaVersion == Self.schemaVersion {
            return env
        }
        let bakName = preserveCorruptSnapshotLocked(rawData)
        throw WorkspaceMemoryError(
            code: .corruptStore,
            ruleId: "corrupt_json_preserved",
            reason: "Malformed workspace-memory.json preserved cleanly at '\(bakName)' without overwriting; inspect or repair before modifying notes."
        )
    }

    private func preserveCorruptSnapshotLocked(_ rawData: Data) -> String {
        let existingBaks = ((try? FileManager.default.contentsOfDirectory(atPath: baseDirectory.path)) ?? [])
            .filter { $0.hasPrefix("workspace-memory.corrupt-") && $0.hasSuffix(".bak") }
            .sorted()
        for existing in existingBaks {
            let url = baseDirectory.appendingPathComponent(existing)
            if let prior = try? Data(contentsOf: url), prior == rawData {
                return existing
            }
        }
        let stamp = Int(Date().timeIntervalSince1970 * 1000)
        let bakName = "workspace-memory.corrupt-\(stamp).bak"
        let bakURL = baseDirectory.appendingPathComponent(bakName, isDirectory: false)
        try? rawData.write(to: bakURL, options: .atomic)
        #if canImport(Darwin) || canImport(Glibc)
        _ = chmod(bakURL.path, mode_t(0o600))
        #endif
        return bakName
    }

    private func saveLocked(_ env: StoredWorkspaceMemoryEnvelope) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(env)
        let dest = POSIXFileLock.stripTrailingSlashes(fileURL.path)
        #if canImport(Darwin) || canImport(Glibc)
        let tmp = POSIXFileLock.stripTrailingSlashes(
            baseDirectory.appendingPathComponent(".workspace-memory.json.tmp.\(UUID().uuidString)").path
        )
        let fd = open(tmp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o600))
        guard fd >= 0 else {
            throw WorkspaceMemoryError(code: .corruptStore, ruleId: "tmp_open", reason: "Failed creating temporary memory file.")
        }
        var closed = false
        defer {
            if !closed { _ = close(fd) }
            _ = unlink(tmp)
        }
        _ = fchmod(fd, mode_t(0o600))
        let fh = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        if !data.isEmpty { try fh.write(contentsOf: data) }
        try? fh.synchronize()
        _ = close(fd)
        closed = true
        guard rename(tmp, dest) == 0 else {
            throw WorkspaceMemoryError(code: .corruptStore, ruleId: "atomic_rename", reason: "Failed committing workspace-memory.json atomically.")
        }
        #else
        try data.write(to: fileURL, options: .atomic)
        #endif
    }
}
