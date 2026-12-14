import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Public names for the free local tool. The display name has a space.
/// The package id, MCP server name, and storage directory use a hyphen.
/// The typed command is `corridor`.
public enum CorridorIdentity {
    public static let displayName = "LaconIQ Corridor"
    public static let packageId = "laconiq-corridor"
    /// MCP `serverInfo.version`. `corridor version` reports this with the handshake.
    public static let version = "1.3.2"
    public static let command = "corridor"
    public static let appId = "com.laconiq.corridor"
    public static let page = "https://corridor.laconiq.ai"

    /// Handshake shown to users: package id and version (`laconiq-corridor 1.3.2`).
    public static let handshake = "\(packageId) \(version)"

    /// One lifetime for approval tickets and element locators: 15 minutes.
    public static let expiryWindow: TimeInterval = 900

    /// Honors https://no-color.org/ when `NO_COLOR` is present and non-empty.
    public static var isNoColorEnabled: Bool {
        if let raw = ProcessInfo.processInfo.environment["NO_COLOR"], !raw.isEmpty {
            return true
        }
        return false
    }

    /// MCP SEP-973 light and dark vector icon descriptors for `serverInfo.icons`.
    public static var serverIcons: [[String: Any]] {
        [
            [
                "src": "\(page)/brand/corridor-icon-light.svg",
                "mimeType": "image/svg+xml",
                "sizes": ["any"],
                "theme": "light"
            ],
            [
                "src": "\(page)/brand/corridor-icon-dark.svg",
                "mimeType": "image/svg+xml",
                "sizes": ["any"],
                "theme": "dark"
            ]
        ]
    }

    public static func storageDirectoryName(uid: uid_t = getuid()) -> String {
        "\(packageId)-\(uid)"
    }

    public static func storageDirectoryURL(uid: uid_t = getuid()) -> URL {
        return URL(fileURLWithPath: resolvedTemporaryRootPath(), isDirectory: true)
            .appendingPathComponent(storageDirectoryName(uid: uid), isDirectory: true)
    }

    /// TMPDIR when it names a private folder. When TMPDIR is missing or is the shared
    /// system /tmp (launchd jobs get one or the other), the macOS per-user temporary folder
    /// that Terminal and apps already get as TMPDIR. 1.3.0 used TMPDIR as given, so a
    /// background job started with TMPDIR=/tmp kept approvals where `corridor approve` and
    /// the Permissions Dashboard could not find them.
    public static func resolvedTemporaryRootPath(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> String {
        let tmp = environment["TMPDIR"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !tmp.isEmpty && !isSharedSystemTemporaryPath(tmp) {
            return tmp
        }
        #if canImport(Darwin)
        if let userTemp = darwinUserTemporaryDirectory() {
            return userTemp
        }
        #endif
        return tmp.isEmpty ? "/tmp" : tmp
    }

    /// True for the machine-wide temp folders every user shares: /tmp, /var/tmp and their
    /// /private forms, with or without a trailing slash.
    public static func isSharedSystemTemporaryPath(_ path: String) -> Bool {
        var p = path.trimmingCharacters(in: .whitespacesAndNewlines)
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return ["/tmp", "/private/tmp", "/var/tmp", "/private/var/tmp"].contains(p)
    }

    /// True when this process has no private TMPDIR, so storage falls back to the per-user folder.
    public static func usesPerUserTemporaryFallback(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> Bool {
        let tmp = environment["TMPDIR"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return tmp.isEmpty || isSharedSystemTemporaryPath(tmp)
    }

    /// Where 1.3.0 background jobs kept state when TMPDIR was not set.
    public static func legacyStorageDirectoryURL(uid: uid_t = getuid()) -> URL {
        URL(fileURLWithPath: "/tmp", isDirectory: true)
            .appendingPathComponent(storageDirectoryName(uid: uid), isDirectory: true)
    }

    #if canImport(Darwin)
    public static func darwinUserTemporaryDirectory() -> String? {
        let length = confstr(_CS_DARWIN_USER_TEMP_DIR, nil, 0)
        guard length > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: length)
        guard confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, length) > 0 else { return nil }
        let path = String(cString: buffer)
        return path.isEmpty ? nil : path
    }
    #endif

    /// Resolves the user's home directory, honoring an explicit `HOME` override first
    /// so Seatbelt and hermetic test harnesses stay strictly isolated.
    public static func resolvedHomeDirectoryPath() -> String {
        if let envHome = ProcessInfo.processInfo.environment["HOME"]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !envHome.isEmpty {
            return stripTrailingSlashes(envHome)
        }
        return stripTrailingSlashes(FileManager.default.homeDirectoryForCurrentUser.path)
    }

    /// Expands leading `~` or `~/` (and `~\` on Windows) against `resolvedHomeDirectoryPath()`.
    public static func expandUserPath(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return trimmed }
        let home = resolvedHomeDirectoryPath()
        guard !home.isEmpty else { return trimmed }
        if trimmed == "~" {
            return home
        }
        if trimmed.hasPrefix("~/") || trimmed.hasPrefix("~\\") {
            let suffix = String(trimmed.dropFirst(2))
            return suffix.isEmpty ? home : "\(home)/\(suffix)"
        }
        return trimmed
    }

    /// Persistent per-user configuration directory (`~/.laconiq/corridor` by default,
    /// overridable via `CORRIDOR_CONFIG_DIR` for isolated testing).
    public static func persistentConfigDirectoryURL() -> URL {
        if let override = ProcessInfo.processInfo.environment["CORRIDOR_CONFIG_DIR"]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !override.isEmpty {
            return URL(fileURLWithPath: expandUserPath(override), isDirectory: true)
        }
        return URL(fileURLWithPath: resolvedHomeDirectoryPath(), isDirectory: true)
            .appendingPathComponent(".laconiq", isDirectory: true)
            .appendingPathComponent("corridor", isDirectory: true)
    }

    public static func approveInstruction(ticketId: String) -> String {
        "A person runs '\(command) approve \(ticketId)' in a terminal, then retries the same action with approval_ticket."
    }

    /// Plain words for what one approval covers, for the AI client and the person approving.
    public static func approvalScopeNote(scope: String?, app: String?) -> String {
        let target = (app?.isEmpty == false) ? app! : "this app"
        if scope == "session" {
            return "Approving this also lets the same AI session keep clicking and typing in \(target) without asking again. It stops when you run '\(command) approvals stop', after 30 minutes without activity, after 8 hours, or when Corridor restarts. Destructive shortcuts stay blocked."
        }
        return "This approval covers this one action only. The next action will ask again."
    }

    private static func stripTrailingSlashes(_ p: String) -> String {
        var out = p
        while out.count > 1 && out.hasSuffix("/") { out.removeLast() }
        return out
    }
}
