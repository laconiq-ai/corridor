import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// MARK: - Approval scope

/// How long one human approval lasts for clicks, typing and key presses.
///
/// - `session` (default): the first action an AI session takes in an app needs a person's
///   approval. Once approved, later actions by the same session in the same app run without
///   asking, until the person stops it (`corridor approvals stop`), the session has been idle
///   for 30 minutes, 8 hours pass, or this Corridor process ends.
/// - `perAction`: strict mode. Every action needs its own approval.
///
/// Some targets always ask, whatever the mode: password and other secure fields, and apps that
/// can run commands, change files anywhere, or change system or password settings
/// (see `SessionApprovalPolicy.alwaysAskBundleIds`). Destructive shortcuts stay blocked.
public enum ApprovalScope: String, Codable, Equatable, Sendable {
    case session
    case perAction = "per-action"

    public static let environmentKey = "CORRIDOR_APPROVAL_MODE"
    public static let settingFileName = "approval-mode"

    public static func parse(_ raw: String?) -> ApprovalScope? {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !value.isEmpty else {
            return nil
        }
        switch value {
        case "session", "per-session", "once-per-session": return .session
        case "per-action", "per-click", "action", "strict": return .perAction
        default: return nil
        }
    }

    public static func settingFileURL() -> URL {
        CorridorIdentity.persistentConfigDirectoryURL().appendingPathComponent(settingFileName, isDirectory: false)
    }

    /// Environment variable first, then the saved setting, then `session`.
    public static func resolvedDefault(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> ApprovalScope {
        if let fromEnv = parse(environment[environmentKey]) { return fromEnv }
        if let data = FileManager.default.contents(atPath: settingFileURL().path),
           let text = String(data: data, encoding: .utf8),
           let saved = parse(text) {
            return saved
        }
        return .session
    }

    public static func saveSetting(_ scope: ApprovalScope) throws {
        let dir = CorridorIdentity.persistentConfigDirectoryURL()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let url = settingFileURL()
        try Data((scope.rawValue + "\n").utf8).write(to: url, options: .atomic)
        _ = chmod(url.path, 0o600)
    }
}

// MARK: - Which targets a session approval may cover

public enum SessionApprovalPolicy {
    public static let maxAge: TimeInterval = 8 * 60 * 60
    public static let idleTimeout: TimeInterval = 30 * 60

    /// Apps with broad reach. Every action in them asks, even in session mode:
    /// terminals and code editors can run commands, Finder can change any file,
    /// System Settings changes the Mac, and password apps hold secrets.
    public static let alwaysAskBundleIds: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "com.mitchellh.ghostty",
        "net.kovidgoyal.kitty",
        "org.alacritty",
        "io.alacritty",
        "com.github.wez.wezterm",
        "com.microsoft.VSCode",
        "com.microsoft.VSCodeInsiders",
        "com.todesktop.230313mzl4w4u92",
        "dev.zed.Zed",
        "com.apple.dt.Xcode",
        "com.jetbrains.intellij",
        "com.jetbrains.pycharm",
        "com.apple.finder",
        "com.apple.systempreferences",
        "com.apple.Settings",
        "com.apple.keychainaccess",
        "com.apple.Passwords",
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.bitwarden.desktop",
        "com.apple.ActivityMonitor",
        "com.apple.ScriptEditor2",
        "com.apple.Automator",
        "com.apple.shortcuts",
        // Open and Save panels of sandboxed apps run in this service; they can reach any folder.
        "com.apple.appkit.xpc.openAndSavePanelService"
    ]

    public static func appKey(for locator: ElementLocator) -> String {
        if let bundle = locator.bundleId?.trimmingCharacters(in: .whitespacesAndNewlines), !bundle.isEmpty {
            return bundle
        }
        return "pid:\(locator.targetPid):\(Int64(locator.processStartTime))"
    }

    /// Why a target must ask every time, or nil when a session approval may cover it.
    public static func alwaysAskReason(for locator: ElementLocator) -> String? {
        if locator.isSecure || locator.role == "AXSecureTextField" || locator.subrole == "AXSecureTextField" {
            return "secure_field"
        }
        if let bundle = locator.bundleId, alwaysAskBundleIds.contains(bundle) {
            return "broad_reach_app"
        }
        return nil
    }
}

// MARK: - Grant record

public struct SessionApprovalGrant: Codable, Equatable, Sendable {
    public let grantId: String
    public let sessionId: String
    public let appKey: String
    public let ticketId: String
    public let approvedBy: String?
    public let ownerPid: Int32
    public let ownerRunId: String
    public let createdAt: Double
    public var lastUsedAt: Double
    public let expiresAt: Double
    public let idleTimeout: Double
    public var uses: Int
    public var status: String // "active" or "stopped"
    public var stoppedAt: Double?
    public var stoppedBy: String?
    /// Who held the desktop session lock when the approval was given (a remote AI session has
    /// its own holder id). A grant only covers actions while the same holder holds the lock.
    public var holder: String?

    public func isLive(now: Double = Date().timeIntervalSince1970) -> Bool {
        status == "active" && now < expiresAt && (now - lastUsedAt) < idleTimeout
    }

    /// Live and its Corridor process is still running.
    public func isActiveForListing(now: Double = Date().timeIntervalSince1970) -> Bool {
        guard isLive(now: now) else { return false }
        return kill(ownerPid, 0) == 0 || errno == EPERM
    }
}

// MARK: - Store

/// Mode-0600 `session-approvals.json` in Corridor's storage directory. The process that ran
/// the approved action writes the grant and is the only process that may use it. The CLI and
/// the Permissions Dashboard read the same file to list grants and to stop them.
public final class SessionApprovalStore: @unchecked Sendable {
    public static let filename = "session-approvals.json"
    /// Identifies this running process, so a grant ends when the process ends.
    public static let currentRunId: String = UUID().uuidString.lowercased()

    public let baseDirectory: URL
    private let lock = NSLock()

    public init(baseDirectory: URL? = nil) {
        self.baseDirectory = baseDirectory ?? CorridorIdentity.storageDirectoryURL()
    }

    private var fileURL: URL { baseDirectory.appendingPathComponent(Self.filename, isDirectory: false) }
    private var lockURL: URL { baseDirectory.appendingPathComponent(".session-approvals.lock", isDirectory: false) }

    // MARK: Writes

    @discardableResult
    public func grant(
        sessionId: String,
        appKey: String,
        ticketId: String,
        approvedBy: String?,
        holder: String? = nil,
        now: Double = Date().timeIntervalSince1970
    ) throws -> SessionApprovalGrant {
        let grant = SessionApprovalGrant(
            grantId: "sap_\(UUID().uuidString.lowercased().prefix(12))",
            sessionId: sessionId,
            appKey: appKey,
            ticketId: ticketId,
            approvedBy: approvedBy,
            ownerPid: getpid(),
            ownerRunId: Self.currentRunId,
            createdAt: now,
            lastUsedAt: now,
            expiresAt: now + SessionApprovalPolicy.maxAge,
            idleTimeout: SessionApprovalPolicy.idleTimeout,
            uses: 0,
            status: "active",
            stoppedAt: nil,
            stoppedBy: nil,
            holder: holder
        )
        try mutate { grants in
            // One grant per session and app in this process: a new approval replaces the old one.
            for i in grants.indices where grants[i].sessionId == sessionId
                && grants[i].appKey == appKey
                && grants[i].ownerRunId == Self.currentRunId
                && grants[i].status == "active" {
                grants[i].status = "stopped"
                grants[i].stoppedAt = now
                grants[i].stoppedBy = "replaced"
            }
            grants.append(grant)
        }
        return grant
    }

    /// Returns the grant that covers this action and records the use, or nil.
    public func useGrant(
        sessionId: String,
        appKey: String,
        holder: String? = nil,
        now: Double = Date().timeIntervalSince1970
    ) -> SessionApprovalGrant? {
        var used: SessionApprovalGrant?
        try? mutate { grants in
            guard let idx = grants.lastIndex(where: {
                $0.sessionId == sessionId
                    && $0.appKey == appKey
                    && $0.ownerRunId == Self.currentRunId
                    && $0.ownerPid == getpid()
                    && $0.holder == holder
                    && $0.isLive(now: now)
            }) else { return }
            grants[idx].lastUsedAt = now
            grants[idx].uses += 1
            used = grants[idx]
        }
        return used
    }

    /// Stops one grant by id, or every active grant when `grantId` is nil. Returns how many stopped.
    @discardableResult
    public func stop(grantId: String? = nil, by: String = "local_operator", now: Double = Date().timeIntervalSince1970) throws -> Int {
        var count = 0
        try mutate { grants in
            for i in grants.indices where grants[i].status == "active" {
                if let id = grantId, grants[i].grantId != id { continue }
                grants[i].status = "stopped"
                grants[i].stoppedAt = now
                grants[i].stoppedBy = by
                count += 1
            }
        }
        return count
    }

    // MARK: Reads

    public func listAll() -> [SessionApprovalGrant] {
        lock.lock()
        defer { lock.unlock() }
        return loadLocked()
    }

    public func listActive(now: Double = Date().timeIntervalSince1970) -> [SessionApprovalGrant] {
        listAll().filter { $0.isActiveForListing(now: now) }
    }

    // MARK: File handling

    private func mutate(_ body: (inout [SessionApprovalGrant]) -> Void) throws {
        lock.lock()
        defer { lock.unlock() }
        try ApprovalStore.ensureDirectorySecurity(baseDirectory)
        let lfd = open(lockURL.path, O_RDWR | O_CREAT | O_NOFOLLOW, S_IRUSR | S_IWUSR)
        guard lfd >= 0 else {
            throw ApprovalError.storagePermissionDenied(path: lockURL.path, reason: "Could not open the session approval lock (errno: \(errno)).")
        }
        defer {
            _ = flock(lfd, LOCK_UN)
            close(lfd)
        }
        _ = flock(lfd, LOCK_EX)
        var grants = loadLocked()
        body(&grants)
        // Keep the file small: drop records that ended more than a day ago.
        let cutoff = Date().timeIntervalSince1970 - 86_400
        grants.removeAll { g in
            let ended = g.stoppedAt ?? min(g.expiresAt, g.lastUsedAt + g.idleTimeout)
            return !g.isLive() && ended < cutoff
        }
        try saveLocked(grants)
    }

    private func loadLocked() -> [SessionApprovalGrant] {
        var st = stat()
        guard lstat(fileURL.path, &st) == 0 else { return [] }
        guard (st.st_mode & S_IFMT) == S_IFREG, st.st_uid == getuid() else { return [] }
        guard let data = FileManager.default.contents(atPath: fileURL.path), !data.isEmpty else { return [] }
        return (try? JSONDecoder().decode([SessionApprovalGrant].self, from: data)) ?? []
    }

    private func saveLocked(_ grants: [SessionApprovalGrant]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        let data = try encoder.encode(grants)
        let tmp = "\(fileURL.path).tmp.\(UUID().uuidString)"
        let fd = open(tmp, O_WRONLY | O_CREAT | O_EXCL, S_IRUSR | S_IWUSR)
        guard fd >= 0 else {
            throw ApprovalError.storagePermissionDenied(path: tmp, reason: "Could not write session approvals (errno: \(errno)).")
        }
        fchmod(fd, 0o600)
        let ok: Bool = data.withUnsafeBytes { buf in
            guard let base = buf.baseAddress, buf.count > 0 else { return true }
            var off = 0
            while off < buf.count {
                let n = write(fd, base.advanced(by: off), buf.count - off)
                if n <= 0 { return false }
                off += n
            }
            return true
        }
        close(fd)
        guard ok, rename(tmp, fileURL.path) == 0 else {
            unlink(tmp)
            throw ApprovalError.storagePermissionDenied(path: fileURL.path, reason: "Could not save session approvals.")
        }
    }
}
