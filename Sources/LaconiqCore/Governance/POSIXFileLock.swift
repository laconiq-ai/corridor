import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Cross-process POSIX advisory file locking (`flock(LOCK_EX)`) and symlink-resolving path canonicalization
/// shared by `PermissionGrantLedger` and `WorkspaceMemoryStore`.
public enum POSIXFileLock {
    public struct LockError: Error, LocalizedError, Sendable {
        public let reason: String
        public var errorDescription: String? { reason }
    }

    @discardableResult
    public static func withExclusiveLock<T>(
        at lockFileURL: URL,
        _ body: () throws -> T
    ) throws -> T {
        let dirURL = lockFileURL.deletingLastPathComponent()
        try ensureSecureDirectory(dirURL)
        #if canImport(Darwin) || canImport(Glibc)
        let lockPath = stripTrailingSlashes(lockFileURL.path)
        let fd = open(lockPath, O_CREAT | O_RDWR | O_NOFOLLOW, mode_t(0o600))
        guard fd >= 0 else {
            throw LockError(reason: "Unable to open lock file '\(lockFileURL.lastPathComponent)' (errno \(errno)).")
        }
        defer {
            _ = flock(fd, LOCK_UN)
            _ = close(fd)
        }
        _ = fchmod(fd, mode_t(0o600))
        var st = stat()
        guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG, st.st_uid == getuid() else {
            throw LockError(reason: "Lock file '\(lockFileURL.lastPathComponent)' failed regular-file or UID check.")
        }
        while true {
            if flock(fd, LOCK_EX) == 0 { break }
            if errno == EINTR { continue }
            throw LockError(reason: "Failed acquiring exclusive flock on '\(lockFileURL.lastPathComponent)' (errno \(errno)).")
        }
        return try body()
        #else
        return try body()
        #endif
    }

    public static func ensureSecureDirectory(_ dirURL: URL) throws {
        let path = stripTrailingSlashes(dirURL.path)
        var st = stat()
        if lstat(path, &st) != 0 {
            guard errno == ENOENT else {
                throw LockError(reason: "Unable to inspect config directory.")
            }
            try FileManager.default.createDirectory(
                at: dirURL,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            guard lstat(path, &st) == 0 else {
                throw LockError(reason: "Unable to verify created config directory.")
            }
        }
        #if canImport(Darwin) || canImport(Glibc)
        guard (st.st_mode & S_IFMT) != S_IFLNK, (st.st_mode & S_IFMT) == S_IFDIR, st.st_uid == getuid() else {
            throw LockError(reason: "Config directory failed symlink or UID check.")
        }
        _ = chmod(path, mode_t(0o700))
        #endif
    }

    public static func canonicalizePathPreservingMissingLeaf(_ rawPath: String) -> String {
        let cleaned = stripTrailingSlashes(URL(fileURLWithPath: rawPath).standardizedFileURL.path)
        guard !cleaned.isEmpty, cleaned != "/" else { return "/" }
        var cur = URL(fileURLWithPath: cleaned)
        var missingTail: [String] = []
        while !FileManager.default.fileExists(atPath: cur.path) && cur.path != "/" {
            let last = cur.lastPathComponent
            if !last.isEmpty && last != "/" {
                missingTail.insert(last, at: 0)
            }
            let parent = cur.deletingLastPathComponent()
            if parent.path == cur.path { break }
            cur = parent
        }
        var resolved = cur.resolvingSymlinksInPath()
        for part in missingTail {
            resolved.appendPathComponent(part, isDirectory: false)
        }
        return stripTrailingSlashes(resolved.path)
    }

    public static func stripTrailingSlashes(_ p: String) -> String {
        var out = p
        while out.count > 1 && out.hasSuffix("/") { out.removeLast() }
        return out
    }
}
