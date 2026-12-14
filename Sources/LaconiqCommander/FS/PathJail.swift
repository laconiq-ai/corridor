import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import LaconiqCore

public struct ResolvedJailPath: Equatable, Sendable {
    public let realPath: String
    public let rootRealPath: String
    public let relativePath: String
    public let isDirectory: Bool
    public let fileSize: UInt64
    public let modifiedAt: Double
    public let posixMode: UInt16

    public init(
        realPath: String,
        rootRealPath: String,
        relativePath: String,
        isDirectory: Bool,
        fileSize: UInt64,
        modifiedAt: Double,
        posixMode: UInt16
    ) {
        self.realPath = realPath
        self.rootRealPath = rootRealPath
        self.relativePath = relativePath
        self.isDirectory = isDirectory
        self.fileSize = fileSize
        self.modifiedAt = modifiedAt
        self.posixMode = posixMode
    }
}

/// Pinned-descriptor, `O_NOFOLLOW` filesystem jail for LaconIQ Corridor Phase 4.
public final class PathJail: @unchecked Sendable {
    private struct PinnedRoot {
        let realPath: String
        let rawPrefix: String
        let fd: Int32
    }

    public let canonicalRoots: [String]
    private let pinnedRoots: [PinnedRoot]

    public init(allowRoots: [String]) throws {
        guard !allowRoots.isEmpty else {
            throw CommanderError.invalidAllowRoot()
        }
        let forbiddenExact = Self.buildForbiddenExactRoots()
        var opened: [PinnedRoot] = []
        var seenRealPaths: Set<String> = []
        do {
            for rawRoot in allowRoots {
                let trimmedView = rawRoot.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmedView.isEmpty, !rawRoot.utf8.contains(0) else {
                    throw CommanderError.invalidAllowRoot("Allow-root path cannot be empty or contain NUL bytes.")
                }
                if trimmedView == "~" {
                    throw CommanderError.invalidAllowRoot("Allow-root cannot be the unscoped user home directory.")
                }
                let expandedRoot = CorridorIdentity.expandUserPath(trimmedView)
                let trimmed = Self.stripTrailingSlashes(expandedRoot)
                var linkStat = stat()
                guard lstat(trimmed, &linkStat) == 0 else {
                    throw CommanderError.invalidAllowRoot("Allow-root does not exist or cannot be inspected.")
                }
                if (linkStat.st_mode & S_IFMT) == S_IFLNK {
                    guard trimmed == "/tmp" else {
                        throw CommanderError.invalidAllowRoot("Allow-root cannot be a symbolic link.")
                    }
                    var targetStat = stat()
                    guard stat(trimmed, &targetStat) == 0, (targetStat.st_mode & S_IFMT) == S_IFDIR else {
                        throw CommanderError.invalidAllowRoot("Allow-root /tmp does not resolve to an existing directory.")
                    }
                } else if (linkStat.st_mode & S_IFMT) != S_IFDIR {
                    throw CommanderError.invalidAllowRoot("Allow-root must be an existing directory.")
                }
                guard let realRoot = Self.canonicalPath(trimmed) else {
                    throw CommanderError.invalidAllowRoot("Failed to resolve canonical path for allow-root.")
                }
                try Self.validateRootAllowed(trimmedRaw: trimmed, realRoot: realRoot, forbiddenExact: forbiddenExact)
                if seenRealPaths.contains(realRoot) { continue }

                let fd = open(realRoot, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                guard fd >= 0 else {
                    throw CommanderError.invalidAllowRoot("Unable to pin allow-root directory descriptor.")
                }
                var fdStat = stat()
                guard fstat(fd, &fdStat) == 0,
                      (fdStat.st_mode & S_IFMT) == S_IFDIR,
                      Self.fdRealPath(fd) == realRoot else {
                    close(fd)
                    throw CommanderError.invalidAllowRoot("Allow-root failed descriptor verification.")
                }
                seenRealPaths.insert(realRoot)
                opened.append(PinnedRoot(realPath: realRoot, rawPrefix: trimmed, fd: fd))
            }
        } catch {
            Self.closeFds(opened.map(\.fd))
            throw error
        }
        self.pinnedRoots = opened
        self.canonicalRoots = opened.map(\.realPath)
    }

    deinit {
        Self.closeFds(pinnedRoots.map(\.fd))
    }

    public func resolveExisting(_ rawPath: String, allowDirectory: Bool = true) throws -> ResolvedJailPath {
        guard !rawPath.isEmpty, !rawPath.utf8.contains(0) else {
            throw CommanderError.fsOutsideAllowRoot("Path cannot be empty or contain NUL bytes.")
        }
        try SecretFileDenylist.assertAllowed(path: rawPath)

        let (root, segments) = try selectRootAndSegments(rawPath)
        if segments.isEmpty {
            guard allowDirectory else {
                throw ServiceError.invalidArgument(argument: "path", reason: "Expected regular file, found directory.")
            }
            var rootStat = stat()
            guard fstat(root.fd, &rootStat) == 0 else {
                throw CommanderError.fsOutsideAllowRoot("Unable to inspect pinned allow-root.")
            }
            return Self.makeResolvedPath(realPath: root.realPath, rootRealPath: root.realPath, st: rootStat, isDir: true)
        }

        let parentSlice = segments.dropLast()
        let leaf = segments[segments.count - 1]
        let (parentFd, openedFds) = try walkDirectorySegments(parentSlice, from: root, createMissing: false)
        defer { Self.closeFds(openedFds) }

        guard leaf != "..", leaf != "..namedfork" else {
            throw CommanderError.fsOutsideAllowRoot("Parent or resource-fork traversal is forbidden.")
        }

        var preStat = stat()
        if fstatat(parentFd, leaf, &preStat, AT_SYMLINK_NOFOLLOW) == 0 {
            let preMode = preStat.st_mode & S_IFMT
            if preMode == S_IFLNK {
                throw CommanderError.fsOutsideAllowRoot("Symbolic link traversal is forbidden inside PathJail.")
            }
            if preMode != S_IFREG && preMode != S_IFDIR {
                throw CommanderError.fsSpecialOrHardlinkDenied()
            }
        } else if errno == ENOENT || errno == ENOTDIR {
            throw ServiceError.invalidArgument(argument: "path", reason: "Target path does not exist.")
        }

        let finalFd = openat(parentFd, leaf, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        if finalFd < 0 {
            let err = errno
            if err == ELOOP || err == EFTYPE {
                throw CommanderError.fsOutsideAllowRoot("Symbolic link traversal is forbidden inside PathJail.")
            }
            if err == ENOENT || err == ENOTDIR {
                throw ServiceError.invalidArgument(argument: "path", reason: "Target path does not exist.")
            }
            throw CommanderError.fsOutsideAllowRoot()
        }
        defer { close(finalFd) }

        var postStat = stat()
        guard fstat(finalFd, &postStat) == 0,
              postStat.st_dev == preStat.st_dev,
              postStat.st_ino == preStat.st_ino else {
            throw CommanderError.fsOutsideAllowRoot("Concurrent inode change detected during PathJail resolution.")
        }
        let fmt = postStat.st_mode & S_IFMT
        if fmt == S_IFDIR {
            guard allowDirectory else {
                throw ServiceError.invalidArgument(argument: "path", reason: "Expected regular file, found directory.")
            }
        } else if fmt == S_IFREG {
            if postStat.st_nlink > 1 {
                throw CommanderError.fsSpecialOrHardlinkDenied("Hardlinked regular files (st_nlink > 1) are forbidden.")
            }
        } else {
            throw CommanderError.fsSpecialOrHardlinkDenied()
        }

        guard let finalRealPath = Self.fdRealPath(finalFd),
              Self.isSameOrSubpath(finalRealPath, root: root.realPath) else {
            throw CommanderError.fsOutsideAllowRoot()
        }
        try SecretFileDenylist.assertAllowed(path: finalRealPath)
        return Self.makeResolvedPath(realPath: finalRealPath, rootRealPath: root.realPath, st: postStat, isDir: fmt == S_IFDIR)
    }

    public func resolveForCreation(
        _ rawPath: String,
        createParentDirs: Bool = true
    ) throws -> (parentDirPath: String, fileName: String, fullTargetPath: String, rootRealPath: String) {
        guard !rawPath.isEmpty, !rawPath.utf8.contains(0) else {
            throw CommanderError.fsOutsideAllowRoot("Path cannot be empty or contain NUL bytes.")
        }
        try SecretFileDenylist.assertAllowed(path: rawPath)

        let (root, segments) = try selectRootAndSegments(rawPath)
        guard !rawPath.hasSuffix("/"), let fileName = segments.last else {
            throw ServiceError.invalidArgument(argument: "path", reason: "Creation path must specify a file name.")
        }
        guard fileName != ".", fileName != "..", fileName != "..namedfork" else {
            throw CommanderError.fsOutsideAllowRoot("Invalid creation target component.")
        }

        let (parentFd, openedFds) = try walkDirectorySegments(segments.dropLast(), from: root, createMissing: createParentDirs)
        defer { Self.closeFds(openedFds) }

        guard let parentDirPath = Self.fdRealPath(parentFd),
              Self.isSameOrSubpath(parentDirPath, root: root.realPath) else {
            throw CommanderError.fsOutsideAllowRoot()
        }
        try SecretFileDenylist.assertAllowed(path: parentDirPath)
        let fullTargetPath = parentDirPath + "/" + fileName
        try SecretFileDenylist.assertAllowed(path: fullTargetPath)

        var targetStat = stat()
        if fstatat(parentFd, fileName, &targetStat, AT_SYMLINK_NOFOLLOW) == 0 {
            let fmt = targetStat.st_mode & S_IFMT
            if fmt == S_IFLNK {
                throw CommanderError.fsOutsideAllowRoot("Refusing to write through symbolic link.")
            }
            if fmt != S_IFREG || targetStat.st_nlink > 1 {
                throw CommanderError.fsSpecialOrHardlinkDenied()
            }
        }
        return (parentDirPath, fileName, fullTargetPath, root.realPath)
    }

    private func selectRootAndSegments(_ rawPath: String) throws -> (PinnedRoot, [String]) {
        let effectivePath: String
        if rawPath == "~" || rawPath.hasPrefix("~/") || rawPath.hasPrefix("~\\") {
            effectivePath = CorridorIdentity.expandUserPath(rawPath)
        } else {
            effectivePath = rawPath
        }
        if !effectivePath.hasPrefix("/") {
            let normalized = try Self.normalizeRelativeSegments(effectivePath)
            return (pinnedRoots[0], normalized)
        }
        let altTmpPath: String? = (effectivePath == "/tmp" || effectivePath.hasPrefix("/tmp/")) ? ("/private" + effectivePath) : nil
        let sortedRoots = pinnedRoots.sorted { $0.realPath.count > $1.realPath.count }
        for root in sortedRoots {
            if let suffix = Self.extractSubpathSuffix(effectivePath, prefix: root.realPath)
                ?? Self.extractSubpathSuffix(effectivePath, prefix: root.rawPrefix)
                ?? altTmpPath.flatMap({ Self.extractSubpathSuffix($0, prefix: root.realPath) }) {
                let normalized = try Self.normalizeRelativeSegments(suffix)
                return (root, normalized)
            }
        }
        throw CommanderError.fsOutsideAllowRoot()
    }

    private func walkDirectorySegments(
        _ segments: ArraySlice<String>,
        from root: PinnedRoot,
        createMissing: Bool
    ) throws -> (Int32, [Int32]) {
        var currentFd = root.fd
        var opened: [Int32] = []
        do {
            for seg in segments {
                guard seg != "..namedfork" else {
                    throw CommanderError.fsOutsideAllowRoot()
                }
                var nextFd = openat(currentFd, seg, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                if nextFd < 0 {
                    let err = errno
                    if err == ELOOP || err == EFTYPE || err == ENOTDIR {
                        var checkSt = stat()
                        if fstatat(currentFd, seg, &checkSt, AT_SYMLINK_NOFOLLOW) == 0 && (checkSt.st_mode & S_IFMT) == S_IFLNK {
                            throw CommanderError.fsOutsideAllowRoot("Symbolic link directory traversal is forbidden.")
                        }
                        if err == ELOOP || err == EFTYPE {
                            throw CommanderError.fsOutsideAllowRoot("Symbolic link directory traversal is forbidden.")
                        }
                    }
                    if err == ENOENT && createMissing {
                        if mkdirat(currentFd, seg, mode_t(0o700)) != 0 && errno != EEXIST {
                            throw ServiceError.invalidArgument(argument: "path", reason: "Failed creating parent directory.")
                        }
                        nextFd = openat(currentFd, seg, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                    }
                }
                guard nextFd >= 0 else {
                    if errno == ENOENT {
                        throw ServiceError.invalidArgument(argument: "path", reason: "Parent directory does not exist.")
                    }
                    throw CommanderError.fsOutsideAllowRoot()
                }
                opened.append(nextFd)
                currentFd = nextFd
            }
            return (currentFd, opened)
        } catch {
            Self.closeFds(opened)
            throw error
        }
    }

    private static func normalizeRelativeSegments(_ rel: String) throws -> [String] {
        var stack: [String] = []
        for raw in rel.split(separator: "/", omittingEmptySubsequences: true) {
            let s = String(raw)
            if s == "." { continue }
            if s == ".." {
                guard !stack.isEmpty else {
                    throw CommanderError.fsOutsideAllowRoot("Parent '..' traversal escapes allow-root.")
                }
                stack.removeLast()
            } else {
                stack.append(s)
            }
        }
        return stack
    }

    private static func extractSubpathSuffix(_ full: String, prefix: String) -> String? {
        let cleanFull = stripTrailingSlashes(full)
        if cleanFull == prefix { return "" }
        let withSlash = prefix.hasSuffix("/") ? prefix : (prefix + "/")
        if cleanFull.hasPrefix(withSlash) {
            return String(cleanFull.dropFirst(withSlash.count))
        }
        return nil
    }

    private static func buildForbiddenExactRoots() -> Set<String> {
        var set: Set<String> = [
            "/", "/System", "/Library", "/etc", "/private/etc",
            "/var", "/private/var", "/usr", "/bin", "/sbin", "/dev"
        ]
        let candidateHomes = [stripTrailingSlashes(NSHomeDirectory()), CorridorIdentity.resolvedHomeDirectoryPath()]
        for home in candidateHomes where !home.isEmpty {
            set.insert(home)
            if let realHome = canonicalPath(home) {
                set.insert(realHome)
                let homeParent = stripTrailingSlashes(URL(fileURLWithPath: realHome).deletingLastPathComponent().path)
                if !homeParent.isEmpty { set.insert(homeParent) }
            }
            let rawParent = stripTrailingSlashes(URL(fileURLWithPath: home).deletingLastPathComponent().path)
            if !rawParent.isEmpty { set.insert(rawParent) }
        }
        return set
    }

    private static func validateRootAllowed(trimmedRaw: String, realRoot: String, forbiddenExact: Set<String>) throws {
        if forbiddenExact.contains(trimmedRaw) || forbiddenExact.contains(realRoot) {
            throw CommanderError.invalidAllowRoot()
        }
        let systemPrefixes = ["/System/", "/Library/Keychains", "/etc/", "/private/etc/", "/dev/"]
        for p in systemPrefixes where realRoot.hasPrefix(p) || realRoot == p {
            throw CommanderError.invalidAllowRoot()
        }
    }

    private static func makeResolvedPath(realPath: String, rootRealPath: String, st: stat, isDir: Bool) -> ResolvedJailPath {
        let rel: String
        if realPath == rootRealPath {
            rel = "."
        } else {
            let prefix = rootRealPath.hasSuffix("/") ? rootRealPath : (rootRealPath + "/")
            rel = realPath.hasPrefix(prefix) ? String(realPath.dropFirst(prefix.count)) : realPath
        }
        #if canImport(Darwin)
        let mtime = Double(st.st_mtimespec.tv_sec) + Double(st.st_mtimespec.tv_nsec) / 1_000_000_000.0
        #else
        let mtime = Double(st.st_mtim.tv_sec) + Double(st.st_mtim.tv_nsec) / 1_000_000_000.0
        #endif
        return ResolvedJailPath(
            realPath: realPath, rootRealPath: rootRealPath, relativePath: rel,
            isDirectory: isDir, fileSize: UInt64(max(0, st.st_size)),
            modifiedAt: mtime, posixMode: UInt16(st.st_mode & 0o7777)
        )
    }

    private static func canonicalPath(_ path: String) -> String? {
        guard let ptr = realpath(path, nil) else { return nil }
        defer { free(ptr) }
        return stripTrailingSlashes(String(cString: ptr))
    }

    private static func fdRealPath(_ fd: Int32) -> String? {
        #if canImport(Darwin)
        var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(fd, F_GETPATH, &buf) == 0 else { return nil }
        return canonicalPath(String(cString: buf))
        #else
        return canonicalPath("/proc/self/fd/\(fd)")
        #endif
    }

    private static func isSameOrSubpath(_ candidate: String, root: String) -> Bool {
        if candidate == root { return true }
        let prefix = root.hasSuffix("/") ? root : (root + "/")
        return candidate.hasPrefix(prefix)
    }

    private static func stripTrailingSlashes(_ p: String) -> String {
        var out = p
        while out.count > 1 && out.hasSuffix("/") { out.removeLast() }
        return out
    }

    private static func closeFds(_ fds: [Int32]) {
        for fd in fds.reversed() where fd >= 0 { _ = close(fd) }
    }
}
