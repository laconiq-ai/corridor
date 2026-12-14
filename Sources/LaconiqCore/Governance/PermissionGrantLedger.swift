import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// MARK: - Two-Drawer Architecture: Drawer A (Human-Only Permission Grant Ledger)

public enum PermissionGrantScope: String, Codable, CaseIterable, Equatable, Sendable {
    case workspaceRoot = "workspace_root"
    case scopedWrites = "scoped_writes"
    case commandPrefix = "command_prefix"
    case clipboard = "clipboard"
    case displayScreenshot = "display_screenshot"
    case appVisibility = "app_visibility"
}

public enum PermissionGrantIssuer: String, Codable, Equatable, Sendable {
    case humanHUD = "macos_hud_hid"
    case humanCLI = "human_cli"
    case humanDashboard = "loopback_dashboard_csrf"
}

public enum PermissionGrantErrorCode: String, Codable, Equatable, Sendable {
    case signatureInvalid = "ERR_GRANT_SIGNATURE_INVALID"
    case grantExpired = "ERR_GRANT_EXPIRED"
    case mcpMutationForbidden = "ERR_GRANT_MCP_MUTATION_FORBIDDEN"
    case invalidGrantScope = "ERR_INVALID_GRANT_SCOPE"
    case interpreterWildcardForbidden = "ERR_INTERPRETER_WILDCARD_FORBIDDEN"
}

public struct PermissionGrantError: Error, LocalizedError, Equatable, Sendable {
    public let code: PermissionGrantErrorCode
    public let reason: String

    public init(code: PermissionGrantErrorCode, reason: String) {
        self.code = code
        self.reason = reason
    }

    public var errorDescription: String? { "\(code.rawValue): \(reason)" }
}

public struct PermissionGrant: Codable, Equatable, Sendable {
    public let grantId: String
    public let scope: PermissionGrantScope
    public let target: String
    public let allowedArgPrefix: [String]
    public let issuedBy: PermissionGrantIssuer
    public let createdAt: Double
    public let expiresAt: Double
    public var revokedAt: Double?
    public let recordHmacSha256: String

    public init(
        grantId: String,
        scope: PermissionGrantScope,
        target: String,
        allowedArgPrefix: [String] = [],
        issuedBy: PermissionGrantIssuer,
        createdAt: Double,
        expiresAt: Double,
        revokedAt: Double? = nil,
        recordHmacSha256: String
    ) {
        self.grantId = grantId
        self.scope = scope
        self.target = target
        self.allowedArgPrefix = allowedArgPrefix
        self.issuedBy = issuedBy
        self.createdAt = createdAt
        self.expiresAt = expiresAt
        self.revokedAt = revokedAt
        self.recordHmacSha256 = recordHmacSha256
    }

    public func isActive(at now: Double = Date().timeIntervalSince1970) -> Bool {
        revokedAt == nil && now < expiresAt && expiresAt > createdAt
    }

    public var canonicalSigningString: String {
        let argsPart = allowedArgPrefix.joined(separator: "\u{001F}")
        let revPart = revokedAt.map { String(format: "%.6f", $0) } ?? "none"
        return [
            "corridor.grant.v1",
            grantId,
            scope.rawValue,
            target,
            argsPart,
            issuedBy.rawValue,
            String(format: "%.6f", createdAt),
            String(format: "%.6f", expiresAt),
            revPart
        ].joined(separator: "|")
    }
}

private struct StoredPermissionGrantEnvelope: Codable {
    let schemaVersion: String
    let updatedAt: Double
    let grants: [PermissionGrant]
    let ledgerHmacSha256: String
}

/// Cross-platform (`macOS`, `Windows`, `Linux`), HMAC-SHA256-sealed, time-boxed capability ledger.
/// Strictly isolated from MCP tool writes: agents can never create, extend, or modify grants.
public final class PermissionGrantLedger: @unchecked Sendable {
    public static let schemaVersion = "corridor.grants.v1"
    public static let minTTLSeconds: TimeInterval = 60.0
    public static let defaultTTLSeconds: TimeInterval = 86_400.0      // 24 hours
    public static let maxTTLSeconds: TimeInterval = 7 * 86_400.0      // 7 days max (no permanent grants)
    public static let inlineCodeFlags: Set<String> = ["-c", "-e", "--eval", "--command"]
    private static let interpreterExact: Set<String> = [
        "*", "sh", "bash", "zsh", "dash", "ksh", "csh", "tcsh", "fish",
        "env", "nohup", "xargs", "caffeinate", "arch", "xcrun",
        "swift", "php", "lua", "perl", "ruby", "osascript", "pwsh", "powershell", "cmd"
    ]
    private static let interpreterPrefixes: [String] = [
        "python", "pypy", "node", "deno", "bun", "ruby", "perl", "java", "dotnet"
    ]

    public static func isInterpreterBinary(_ target: String) -> Bool {
        let trimmed = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let base = URL(fileURLWithPath: trimmed).lastPathComponent.lowercased()
        if base.isEmpty || interpreterExact.contains(base) { return true }
        return interpreterPrefixes.contains { base.hasPrefix($0) }
    }

    public let baseDirectory: URL
    private let ledgerFileURL: URL
    private let keyFileURL: URL
    private let lockFileURL: URL
    private let lock = NSLock()

    public init(baseDirectory: URL? = nil) throws {
        let dir = baseDirectory ?? CorridorIdentity.persistentConfigDirectoryURL()
        self.baseDirectory = dir
        self.ledgerFileURL = dir.appendingPathComponent("grants.json", isDirectory: false)
        self.keyFileURL = dir.appendingPathComponent("ledger.key", isDirectory: false)
        self.lockFileURL = dir.appendingPathComponent(".grants.lock", isDirectory: false)
        try Self.ensureSecureDirectory(dir)
    }

    private func withLedgerTransaction<T>(_ body: () throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        do {
            return try POSIXFileLock.withExclusiveLock(at: lockFileURL, body)
        } catch let pErr as PermissionGrantError {
            throw pErr
        } catch {
            throw PermissionGrantError(code: .signatureInvalid, reason: error.localizedDescription)
        }
    }

    // MARK: - Human-Only Grant Creation & Revocation

    @discardableResult
    public func issueGrant(
        scope: PermissionGrantScope,
        target: String,
        allowedArgPrefix: [String] = [],
        ttlSeconds: TimeInterval = PermissionGrantLedger.defaultTTLSeconds,
        issuedBy: PermissionGrantIssuer,
        now: Double = Date().timeIntervalSince1970
    ) throws -> PermissionGrant {
        let trimmedTarget = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTarget.isEmpty, !trimmedTarget.utf8.contains(0) else {
            throw PermissionGrantError(code: .invalidGrantScope, reason: "Grant target must be non-empty.")
        }
        if allowedArgPrefix.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || $0.utf8.contains(0) }) {
            throw PermissionGrantError(code: .invalidGrantScope, reason: "Grant allowedArgPrefix entries must be non-empty.")
        }
        guard ttlSeconds.isFinite, ttlSeconds >= Self.minTTLSeconds, ttlSeconds <= Self.maxTTLSeconds else {
            throw PermissionGrantError(
                code: .invalidGrantScope,
                reason: "Grant TTL must be between \(Int(Self.minTTLSeconds))s and \(Int(Self.maxTTLSeconds))s (permanent grants are forbidden)."
            )
        }

        let normalizedTarget: String
        if scope == .workspaceRoot || scope == .scopedWrites {
            let expanded = CorridorIdentity.expandUserPath(trimmedTarget)
            let rawHome = Self.stripTrailingSlashes(CorridorIdentity.resolvedHomeDirectoryPath())
            let canonHome = POSIXFileLock.canonicalizePathPreservingMissingLeaf(rawHome)
            let canonTarget = POSIXFileLock.canonicalizePathPreservingMissingLeaf(expanded)
            if expanded == rawHome || expanded == "/" || canonTarget == canonHome || canonTarget == "/" {
                throw PermissionGrantError(code: .invalidGrantScope, reason: "Cannot grant unscoped home or root directory.")
            }
            normalizedTarget = canonTarget
        } else {
            normalizedTarget = trimmedTarget
        }
        if scope == .commandPrefix && Self.isInterpreterBinary(normalizedTarget) {
            let firstFlag = allowedArgPrefix.first?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            if allowedArgPrefix.isEmpty || Self.inlineCodeFlags.contains(firstFlag) {
                throw PermissionGrantError(
                    code: .interpreterWildcardForbidden,
                    reason: "Interpreter command_prefix grants require a safe non-empty subcommand prefix (excluding -c/-e)."
                )
            }
        }

        return try withLedgerTransaction {
            let key = try loadOrCreateSecretKeyLocked()
            var current = try loadVerifiedGrantsLocked(key: key)
            let grantId = "grt_\(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(20))"
            let expiresAt = now + ttlSeconds

            let draft = PermissionGrant(
                grantId: grantId, scope: scope, target: normalizedTarget,
                allowedArgPrefix: allowedArgPrefix, issuedBy: issuedBy,
                createdAt: now, expiresAt: expiresAt, revokedAt: nil, recordHmacSha256: ""
            )
            let recordMac = Self.hmacSHA256Hex(message: draft.canonicalSigningString, key: key)
            let sealed = PermissionGrant(
                grantId: draft.grantId, scope: draft.scope, target: draft.target,
                allowedArgPrefix: draft.allowedArgPrefix, issuedBy: draft.issuedBy,
                createdAt: draft.createdAt, expiresAt: draft.expiresAt,
                revokedAt: nil, recordHmacSha256: recordMac
            )

            for idx in current.indices {
                if current[idx].scope == scope &&
                    current[idx].target == normalizedTarget &&
                    current[idx].allowedArgPrefix == allowedArgPrefix &&
                    current[idx].revokedAt == nil {
                    current[idx] = resealRevoked(current[idx], revokedAt: now, key: key)
                }
            }
            current.append(sealed)
            try saveVerifiedGrantsLocked(current, key: key, now: now)
            return sealed
        }
    }

    @discardableResult
    public func revokeGrant(grantId: String, now: Double = Date().timeIntervalSince1970) throws -> Bool {
        try withLedgerTransaction {
            let key = try loadOrCreateSecretKeyLocked()
            var current = try loadVerifiedGrantsLocked(key: key)
            var changed = false
            for idx in current.indices where current[idx].grantId == grantId && current[idx].revokedAt == nil {
                current[idx] = resealRevoked(current[idx], revokedAt: now, key: key)
                changed = true
            }
            if changed {
                try saveVerifiedGrantsLocked(current, key: key, now: now)
            }
            return changed
        }
    }

    @discardableResult
    public func revokeAll(now: Double = Date().timeIntervalSince1970) throws -> Int {
        try withLedgerTransaction {
            let key = try loadOrCreateSecretKeyLocked()
            var current = try loadVerifiedGrantsLocked(key: key)
            var count = 0
            for idx in current.indices where current[idx].revokedAt == nil {
                current[idx] = resealRevoked(current[idx], revokedAt: now, key: key)
                count += 1
            }
            if count > 0 {
                try saveVerifiedGrantsLocked(current, key: key, now: now)
            }
            return count
        }
    }

    // MARK: - Fail-Closed Verification & Queries

    public func listAllGrants(includeInactive: Bool = false, now: Double = Date().timeIntervalSince1970) throws -> [PermissionGrant] {
        try withLedgerTransaction {
            let key = try loadOrCreateSecretKeyLocked()
            let all = try loadVerifiedGrantsLocked(key: key)
            if includeInactive { return all }
            return all.filter { $0.isActive(at: now) }
        }
    }

    public func activeWorkspaceRoots(now: Double = Date().timeIntervalSince1970) throws -> [String] {
        let grants = try listAllGrants(includeInactive: false, now: now)
        var seen = Set<String>()
        var ordered: [String] = []
        for g in grants where g.scope == .workspaceRoot || g.scope == .scopedWrites {
            let canon = POSIXFileLock.canonicalizePathPreservingMissingLeaf(g.target)
            if !seen.contains(canon) {
                seen.insert(canon)
                ordered.append(canon)
            }
        }
        return ordered
    }

    public func hasActiveScopedWriteGrant(forTargetPath path: String, now: Double = Date().timeIntervalSince1970) throws -> Bool {
        let cleanPath = POSIXFileLock.canonicalizePathPreservingMissingLeaf(CorridorIdentity.expandUserPath(path))
        let grants = try listAllGrants(includeInactive: false, now: now)
        return grants.contains { g in
            guard g.scope == .scopedWrites else { return false }
            let canonTarget = POSIXFileLock.canonicalizePathPreservingMissingLeaf(g.target)
            return cleanPath == canonTarget || cleanPath.hasPrefix(canonTarget + "/")
        }
    }

    public func hasActiveCommandGrant(
        executableRealPath: String,
        arguments: [String],
        now: Double = Date().timeIntervalSince1970
    ) throws -> Bool {
        let grants = try listAllGrants(includeInactive: false, now: now)
        return grants.contains { g in
            guard g.scope == .commandPrefix else { return false }
            let targetMatch = (g.target == "*" || g.target == executableRealPath || URL(fileURLWithPath: executableRealPath).lastPathComponent == g.target)
            guard targetMatch else { return false }
            return arguments.starts(with: g.allowedArgPrefix)
        }
    }

    public func hasActiveSimpleScope(_ scope: PermissionGrantScope, target: String = "*", now: Double = Date().timeIntervalSince1970) throws -> Bool {
        let grants = try listAllGrants(includeInactive: false, now: now)
        return grants.contains { g in
            g.scope == scope && (g.target == "*" || g.target.caseInsensitiveCompare(target) == .orderedSame)
        }
    }

    public static func assertNoMCPGrantMutation(toolName: String) throws {
        let lower = toolName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.hasPrefix("corridor_grant") || lower.hasPrefix("corridor_permission") || lower == "grants_write" {
            throw PermissionGrantError(
                code: .mcpMutationForbidden,
                reason: "MCP agents are strictly forbidden from creating, modifying, or revoking Corridor permission grants."
            )
        }
    }

    // MARK: - Internal Cryptographic Sealing (Pure Cross-Platform RFC 2104 HMAC-SHA256)

    private func resealRevoked(_ g: PermissionGrant, revokedAt: Double, key: Data) -> PermissionGrant {
        let draft = PermissionGrant(
            grantId: g.grantId, scope: g.scope, target: g.target,
            allowedArgPrefix: g.allowedArgPrefix, issuedBy: g.issuedBy,
            createdAt: g.createdAt, expiresAt: g.expiresAt,
            revokedAt: revokedAt, recordHmacSha256: ""
        )
        let mac = Self.hmacSHA256Hex(message: draft.canonicalSigningString, key: key)
        return PermissionGrant(
            grantId: draft.grantId, scope: draft.scope, target: draft.target,
            allowedArgPrefix: draft.allowedArgPrefix, issuedBy: draft.issuedBy,
            createdAt: draft.createdAt, expiresAt: draft.expiresAt,
            revokedAt: revokedAt, recordHmacSha256: mac
        )
    }

    public static func computeLedgerMac(grants: [PermissionGrant], key: Data) -> String {
        let joined = grants.map { "\($0.grantId):\($0.recordHmacSha256)" }.joined(separator: ",")
        return hmacSHA256Hex(message: "\(schemaVersion)|\(joined)", key: key)
    }

    public static func hmacSHA256Hex(message: String, key: Data) -> String {
        let blockSize = 64
        var keyBytes = [UInt8](key)
        if keyBytes.count > blockSize {
            keyBytes = hexToBytes(DigestEngine.sha256(Data(keyBytes)))
        }
        if keyBytes.count < blockSize {
            keyBytes.append(contentsOf: repeatElement(0, count: blockSize - keyBytes.count))
        }
        let ipad = keyBytes.map { $0 ^ 0x36 }
        let opad = keyBytes.map { $0 ^ 0x5c }

        var inner = Data(ipad)
        inner.append(Data(message.utf8))
        let innerHash = hexToBytes(DigestEngine.sha256(inner))

        var outer = Data(opad)
        outer.append(Data(innerHash))
        return DigestEngine.sha256(outer)
    }

    private static func constantTimeEqualHex(_ a: String, _ b: String) -> Bool {
        let ab = Array(a.lowercased().utf8)
        let bb = Array(b.lowercased().utf8)
        guard ab.count == bb.count, !ab.isEmpty else { return false }
        var diff: UInt8 = 0
        for (x, y) in zip(ab, bb) { diff |= (x ^ y) }
        return diff == 0
    }

    private static func hexToBytes(_ hex: String) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(hex.count / 2)
        var idx = hex.startIndex
        while idx < hex.endIndex {
            let next = hex.index(idx, offsetBy: 2, limitedBy: hex.endIndex) ?? hex.endIndex
            if let byte = UInt8(hex[idx..<next], radix: 16) {
                out.append(byte)
            }
            idx = next
        }
        return out
    }

    private func loadOrCreateSecretKeyLocked() throws -> Data {
        try Self.ensureSecureDirectory(baseDirectory)
        if let existing = try Self.readSecureFile(at: keyFileURL) {
            guard existing.count == 32 else {
                throw PermissionGrantError(code: .signatureInvalid, reason: "Invalid permission ledger HMAC key length.")
            }
            return existing
        }
        var rng = SystemRandomNumberGenerator()
        let key = Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &rng) })
        try Self.writeSecureFile(key, to: keyFileURL, in: baseDirectory)
        return key
    }

    private func loadVerifiedGrantsLocked(key: Data) throws -> [PermissionGrant] {
        guard let raw = try Self.readSecureFile(at: ledgerFileURL) else {
            return []
        }
        guard let env = try? JSONDecoder().decode(StoredPermissionGrantEnvelope.self, from: raw),
              env.schemaVersion == Self.schemaVersion else {
            throw PermissionGrantError(code: .signatureInvalid, reason: "Corrupted or unsupported permission ledger format.")
        }
        for grant in env.grants {
            let expectedRecordMac = Self.hmacSHA256Hex(message: grant.canonicalSigningString, key: key)
            guard Self.constantTimeEqualHex(grant.recordHmacSha256, expectedRecordMac) else {
                throw PermissionGrantError(code: .signatureInvalid, reason: "Permission grant '\(grant.grantId)' failed HMAC tamper check.")
            }
        }
        let expectedLedgerMac = Self.computeLedgerMac(grants: env.grants, key: key)
        guard Self.constantTimeEqualHex(env.ledgerHmacSha256, expectedLedgerMac) else {
            throw PermissionGrantError(code: .signatureInvalid, reason: "Permission ledger envelope failed HMAC tamper check.")
        }
        return env.grants
    }

    private func saveVerifiedGrantsLocked(_ grants: [PermissionGrant], key: Data, now: Double) throws {
        let env = StoredPermissionGrantEnvelope(
            schemaVersion: Self.schemaVersion,
            updatedAt: now,
            grants: grants,
            ledgerHmacSha256: Self.computeLedgerMac(grants: grants, key: key)
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(env)
        try Self.writeSecureFile(data, to: ledgerFileURL, in: baseDirectory)
    }

    private static func ensureSecureDirectory(_ dirURL: URL) throws {
        let path = stripTrailingSlashes(dirURL.path)
        var st = stat()
        if lstat(path, &st) != 0 {
            guard errno == ENOENT else {
                throw PermissionGrantError(code: .signatureInvalid, reason: "Unable to inspect permission ledger directory.")
            }
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            guard lstat(path, &st) == 0 else {
                throw PermissionGrantError(code: .signatureInvalid, reason: "Unable to verify created permission ledger directory.")
            }
        }
        #if canImport(Darwin) || canImport(Glibc)
        guard (st.st_mode & S_IFMT) != S_IFLNK, (st.st_mode & S_IFMT) == S_IFDIR, st.st_uid == getuid() else {
            throw PermissionGrantError(code: .signatureInvalid, reason: "Permission ledger directory failed symlink or UID check.")
        }
        _ = chmod(path, mode_t(0o700))
        #endif
    }

    private static func readSecureFile(at url: URL) throws -> Data? {
        let path = stripTrailingSlashes(url.path)
        var st = stat()
        if lstat(path, &st) != 0 {
            if errno == ENOENT { return nil }
            throw PermissionGrantError(code: .signatureInvalid, reason: "Unable to stat ledger file.")
        }
        #if canImport(Darwin) || canImport(Glibc)
        guard (st.st_mode & S_IFMT) == S_IFREG, st.st_uid == getuid(), (st.st_mode & mode_t(0o077)) == 0 else {
            throw PermissionGrantError(code: .signatureInvalid, reason: "Ledger file failed regular-file, UID, or 0600 mode check.")
        }
        let fd = open(path, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else { throw PermissionGrantError(code: .signatureInvalid, reason: "Failed opening ledger file.") }
        defer { _ = close(fd) }
        return try FileHandle(fileDescriptor: fd, closeOnDealloc: false).readToEnd() ?? Data()
        #else
        return try Data(contentsOf: url)
        #endif
    }

    private static func writeSecureFile(_ data: Data, to url: URL, in dirURL: URL) throws {
        let dest = stripTrailingSlashes(url.path)
        var st = stat()
        if lstat(dest, &st) == 0 && (st.st_mode & S_IFMT) == S_IFLNK {
            throw PermissionGrantError(code: .signatureInvalid, reason: "Refusing to overwrite symlink ledger file.")
        }
        let tmp = stripTrailingSlashes(dirURL.appendingPathComponent(".\(url.lastPathComponent).tmp.\(UUID().uuidString)").path)
        #if canImport(Darwin) || canImport(Glibc)
        let fd = open(tmp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o600))
        guard fd >= 0 else { throw PermissionGrantError(code: .signatureInvalid, reason: "Failed creating temporary ledger file.") }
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
            throw PermissionGrantError(code: .signatureInvalid, reason: "Failed committing ledger file atomically.")
        }
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }

    private static func stripTrailingSlashes(_ p: String) -> String {
        var out = p
        while out.count > 1 && out.hasSuffix("/") { out.removeLast() }
        return out
    }
}
