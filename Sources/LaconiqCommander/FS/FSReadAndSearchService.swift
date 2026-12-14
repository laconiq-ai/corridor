import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
#if canImport(CryptoKit)
import CryptoKit
#endif
import LaconiqCore

public struct FSReadOutput: Codable, Equatable, Sendable {
    public let path: String
    public let encoding: String
    public let content: String
    public let byteLength: Int
    public let totalFileSize: UInt64
    public let truncated: Bool
    public let sha256: String
}

public struct FSStatOutput: Codable, Equatable, Sendable {
    public let path: String
    public let isDirectory: Bool
    public let sizeBytes: UInt64
    public let modifiedAt: Double
    public let posixPermissions: String
    public let sha256: String?
}

public struct FSListEntry: Codable, Equatable, Sendable {
    public let relativePath: String
    public let isDirectory: Bool
    public let sizeBytes: UInt64
}

public struct FSSearchMatch: Codable, Equatable, Sendable {
    public let relativePath: String
    public let lineNumber: Int
    public let linePreview: String
}

/// Jailed filesystem read, stat, directory walk, and content search for LaconIQ Corridor Phase 4.
public final class FSReadAndSearchService: @unchecked Sendable {
    public static let maxReadBytes = 2 * 1024 * 1024
    public static let maxStatHashBytes: UInt64 = 64 * 1024 * 1024
    public static let maxListEntries = 2_000
    public static let maxSearchFilesVisited = 10_000
    public static let maxSearchWallSeconds: Double = 5.0

    public let jail: PathJail

    public init(jail: PathJail) {
        self.jail = jail
    }

    public static func sha256Hex(_ data: Data) -> String {
        #if canImport(CryptoKit)
        let hex = Array("0123456789abcdef".utf8)
        var out = [UInt8]()
        out.reserveCapacity(64)
        for byte in SHA256.hash(data: data) {
            out.append(hex[Int(byte >> 4)])
            out.append(hex[Int(byte & 0x0f)])
        }
        return String(decoding: out, as: UTF8.self)
        #else
        if let utf8 = String(data: data, encoding: .utf8) { return DigestEngine.sha256(utf8) }
        return DigestEngine.sha256(data.base64EncodedString())
        #endif
    }

    public func readFile(path: String, offset: UInt64 = 0, length: Int? = nil) throws -> FSReadOutput {
        try SecretFileDenylist.assertAllowed(path: path)
        if let length {
            if length < 0 {
                throw ServiceError.invalidArgument(argument: "length", reason: "length must be non-negative.")
            }
            if length > Self.maxReadBytes {
                throw CommanderError.resourceCapExceeded("fs_read requested length exceeds 2 MiB per-call limit.")
            }
        }
        let resolved = try jail.resolveExisting(path, allowDirectory: false)
        try Self.assertRelativeAllowed(resolved)
        let opened = try Self.openVerifiedRegularFile(path: resolved.realPath)
        defer { _ = close(opened.descriptor) }

        let actualSize = opened.fileSize
        let remaining: UInt64 = offset < actualSize ? (actualSize - offset) : 0
        let effectiveLen: Int
        if let length {
            effectiveLen = Int(min(UInt64(length), remaining))
        } else {
            guard remaining <= UInt64(Self.maxReadBytes) else {
                throw CommanderError.resourceCapExceeded("fs_read exceeds 2 MiB per-call limit; pass offset and length <= 2097152.")
            }
            effectiveLen = Int(remaining)
        }

        let sliceData = try Self.preadAll(fd: opened.descriptor, offset: offset, count: effectiveLen)
        let digest: String
        if actualSize <= Self.maxStatHashBytes {
            if offset == 0 && UInt64(sliceData.count) == actualSize {
                digest = Self.sha256Hex(sliceData)
            } else {
                digest = Self.sha256Hex(try Self.preadAll(fd: opened.descriptor, offset: 0, count: Int(actualSize)))
            }
        } else {
            digest = Self.sha256Hex(sliceData)
        }
        let utf8Text = sliceData.contains(0x00) ? nil : String(data: sliceData, encoding: .utf8)
        return FSReadOutput(
            path: resolved.realPath,
            encoding: utf8Text != nil ? "utf-8" : "base64",
            content: utf8Text ?? sliceData.base64EncodedString(),
            byteLength: sliceData.count,
            totalFileSize: actualSize,
            truncated: (offset + UInt64(sliceData.count)) < actualSize,
            sha256: digest
        )
    }

    public func statPath(path: String) throws -> FSStatOutput {
        try SecretFileDenylist.assertAllowed(path: path)
        let resolved = try jail.resolveExisting(path, allowDirectory: true)
        try Self.assertRelativeAllowed(resolved)
        let perms = String(format: "%04o", Int(resolved.posixMode & 0o7777))
        var digest: String? = nil
        if !resolved.isDirectory && resolved.fileSize <= Self.maxStatHashBytes {
            let opened = try Self.openVerifiedRegularFile(path: resolved.realPath)
            defer { _ = close(opened.descriptor) }
            if opened.fileSize <= Self.maxStatHashBytes {
                digest = Self.sha256Hex(try Self.preadAll(fd: opened.descriptor, offset: 0, count: Int(opened.fileSize)))
            }
        }
        return FSStatOutput(
            path: resolved.realPath,
            isDirectory: resolved.isDirectory,
            sizeBytes: resolved.fileSize,
            modifiedAt: resolved.modifiedAt,
            posixPermissions: perms,
            sha256: digest
        )
    }

    public func listDirectory(
        path: String = ".", maxDepth: Int = 3, glob: String? = nil
    ) throws -> (entries: [FSListEntry], truncated: Bool) {
        try SecretFileDenylist.assertAllowed(path: path)
        let base = try jail.resolveExisting(path, allowDirectory: true)
        try Self.assertRelativeAllowed(base)
        guard base.isDirectory else {
            throw ServiceError.invalidArgument(argument: "path", reason: "Target path is not a directory.")
        }
        let clampedDepth = min(max(1, maxDepth), 16)
        let activeGlob = (glob?.isEmpty == false) ? glob : nil
        var entries: [FSListEntry] = []
        var truncated = false

        func walk(dirPath: String, depth: Int, isRoot: Bool) throws {
            let names: [String]
            if isRoot {
                names = try FileManager.default.contentsOfDirectory(atPath: dirPath).sorted()
            } else {
                guard let sub = try? FileManager.default.contentsOfDirectory(atPath: dirPath) else { return }
                names = sub.sorted()
            }
            for name in names where name != "." && name != ".." {
                let childPath = dirPath == "/" ? "/\(name)" : "\(dirPath)/\(name)"
                let relPath = Self.makeRelativePath(root: base.rootRealPath, fullPath: childPath)
                guard let info = Self.lstatAllowedEntry(fullPath: childPath, relPath: relPath, name: name) else { continue }
                if Self.globAllows(activeGlob, name: name, relPath: relPath) {
                    if entries.count >= Self.maxListEntries { truncated = true; return }
                    entries.append(FSListEntry(relativePath: relPath, isDirectory: info.isDir, sizeBytes: info.isDir ? 0 : info.size))
                }
                if info.isDir && depth < clampedDepth {
                    try walk(dirPath: childPath, depth: depth + 1, isRoot: false)
                    if truncated { return }
                }
            }
        }
        try walk(dirPath: base.realPath, depth: 1, isRoot: true)
        return (entries: entries, truncated: truncated)
    }

    public func searchFiles(
        path: String = ".", pattern: String, isRegex: Bool = false, maxResults: Int = 100
    ) throws -> (matches: [FSSearchMatch], filesVisited: Int, truncated: Bool) {
        guard !pattern.isEmpty else {
            throw ServiceError.invalidArgument(argument: "pattern", reason: "Search pattern must not be empty.")
        }
        let compiledRegex: NSRegularExpression?
        if isRegex {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
                throw ServiceError.invalidArgument(argument: "pattern", reason: "Invalid regular expression.")
            }
            compiledRegex = regex
        } else {
            compiledRegex = nil
        }
        try SecretFileDenylist.assertAllowed(path: path)
        let base = try jail.resolveExisting(path, allowDirectory: true)
        try Self.assertRelativeAllowed(base)
        let clampedMax = min(max(1, maxResults), 500)
        let deadline = ProcessInfo.processInfo.systemUptime + Self.maxSearchWallSeconds
        var matches: [FSSearchMatch] = []
        var filesVisited = 0
        var truncated = false

        func inspectFile(fullPath: String, relPath: String) {
            guard let opened = try? Self.openVerifiedRegularFile(path: fullPath) else { return }
            defer { _ = close(opened.descriptor) }
            guard opened.fileSize <= UInt64(Self.maxReadBytes) else { return }
            filesVisited += 1
            guard let data = try? Self.preadAll(fd: opened.descriptor, offset: 0, count: Int(opened.fileSize)),
                  !data.contains(0x00), let text = String(data: data, encoding: .utf8) else { return }
            var lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            if text.hasSuffix("\n"), lines.last?.isEmpty == true { lines.removeLast() }
            for (idx, rawLine) in lines.enumerated() {
                let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : String(rawLine)
                let isHit: Bool
                if let regex = compiledRegex {
                    isHit = regex.firstMatch(in: line, range: NSRange(line.startIndex..<line.endIndex, in: line)) != nil
                } else {
                    isHit = line.contains(pattern)
                }
                if isHit {
                    if matches.count >= clampedMax { truncated = true; return }
                    let preview = line.count > 240 ? String(line.prefix(240)) : line
                    matches.append(FSSearchMatch(relativePath: relPath, lineNumber: idx + 1, linePreview: preview))
                }
            }
        }

        if !base.isDirectory {
            inspectFile(fullPath: base.realPath, relPath: base.relativePath)
        } else {
            var stack = [base.realPath]
            while let dirPath = stack.popLast() {
                if ProcessInfo.processInfo.systemUptime >= deadline { truncated = true; break }
                guard let names = try? FileManager.default.contentsOfDirectory(atPath: dirPath) else { continue }
                var subDirs: [String] = []
                for name in names.sorted() where name != "." && name != ".." {
                    if ProcessInfo.processInfo.systemUptime >= deadline { truncated = true; break }
                    let childPath = dirPath == "/" ? "/\(name)" : "\(dirPath)/\(name)"
                    let relPath = Self.makeRelativePath(root: base.rootRealPath, fullPath: childPath)
                    guard let info = Self.lstatAllowedEntry(fullPath: childPath, relPath: relPath, name: name) else { continue }
                    if info.isDir {
                        subDirs.append(childPath)
                    } else if info.size <= UInt64(Self.maxReadBytes) {
                        if filesVisited >= Self.maxSearchFilesVisited { truncated = true; break }
                        inspectFile(fullPath: childPath, relPath: relPath)
                        if truncated { break }
                    }
                }
                if truncated { break }
                stack.append(contentsOf: subDirs.reversed())
            }
        }
        matches.sort { $0.relativePath != $1.relativePath ? $0.relativePath < $1.relativePath : $0.lineNumber < $1.lineNumber }
        return (matches: matches, filesVisited: filesVisited, truncated: truncated)
    }

    private static func assertRelativeAllowed(_ resolved: ResolvedJailPath) throws {
        if resolved.relativePath != "." && !resolved.relativePath.isEmpty {
            try SecretFileDenylist.assertAllowed(path: resolved.relativePath)
        }
    }

    private static func lstatAllowedEntry(fullPath: String, relPath: String, name: String) -> (isDir: Bool, size: UInt64)? {
        var st = stat()
        guard lstat(fullPath, &st) == 0 else { return nil }
        let fileType = st.st_mode & mode_t(S_IFMT)
        if fileType == mode_t(S_IFLNK) { return nil }
        let isDir = fileType == mode_t(S_IFDIR), isReg = fileType == mode_t(S_IFREG)
        if (!isDir && !isReg) || (isReg && UInt64(st.st_nlink) > 1) { return nil }
        if SecretFileDenylist.isDenied(path: relPath) || SecretFileDenylist.isDenied(path: name) { return nil }
        return (isDir: isDir, size: UInt64(max(0, Int64(st.st_size))))
    }

    private static func openVerifiedRegularFile(path: String) throws -> (descriptor: Int32, fileSize: UInt64) {
        let fd = open(path, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else {
            if errno == ELOOP || errno == EFTYPE { throw CommanderError.fsOutsideAllowRoot() }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        var st = stat()
        guard fstat(fd, &st) == 0 else { _ = close(fd); throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard (st.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG), UInt64(st.st_nlink) <= 1 else {
            _ = close(fd)
            throw CommanderError.fsSpecialOrHardlinkDenied()
        }
        return (descriptor: fd, fileSize: UInt64(max(0, Int64(st.st_size))))
    }

    private static func preadAll(fd: Int32, offset: UInt64, count: Int) throws -> Data {
        if count <= 0 { return Data() }
        var buffer = Data(count: count)
        let readCount = try buffer.withUnsafeMutableBytes { rawBuf -> Int in
            guard let base = rawBuf.baseAddress else { return 0 }
            var total = 0
            while total < count {
                let n = pread(fd, base.advanced(by: total), count - total, off_t(Int64(offset) + Int64(total)))
                if n > 0 { total += n }
                else if n == 0 { break }
                else if errno == EINTR { continue }
                else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            }
            return total
        }
        if readCount < count { buffer.removeSubrange(readCount..<count) }
        return buffer
    }

    private static func makeRelativePath(root: String, fullPath: String) -> String {
        if fullPath == root { return "." }
        let prefix = root.hasSuffix("/") ? root : (root + "/")
        return fullPath.hasPrefix(prefix) ? String(fullPath.dropFirst(prefix.count)) : fullPath
    }

    private static func globAllows(_ glob: String?, name: String, relPath: String) -> Bool {
        guard let pattern = glob else { return true }
        return pattern.contains("/") ? matchesGlob(pattern: pattern, candidate: relPath) : matchesGlob(pattern: pattern, candidate: name)
    }

    private static func matchesGlob(pattern: String, candidate: String) -> Bool {
        let p = Array(pattern), s = Array(candidate)
        var pi = 0, si = 0, matchIdx = 0
        var starIdx: Int? = nil
        while si < s.count {
            if pi < p.count && (p[pi] == "?" || p[pi] == s[si]) { pi += 1; si += 1 }
            else if pi < p.count && p[pi] == "*" { starIdx = pi; matchIdx = si; pi += 1 }
            else if let star = starIdx { pi = star + 1; matchIdx += 1; si = matchIdx }
            else { return false }
        }
        while pi < p.count && p[pi] == "*" { pi += 1 }
        return pi == p.count
    }
}
