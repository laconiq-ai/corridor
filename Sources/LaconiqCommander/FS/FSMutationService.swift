import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import LaconiqCore

public enum FSMutationResult<T: Equatable & Sendable>: Equatable, Sendable {
    case approvalRequired(ApprovalTicket)
    case executed(T)
}

public struct FSWriteSummary: Codable, Equatable, Sendable {
    public let path: String
    public let byteCount: Int
    public let sha256: String
    public let created: Bool
}

public struct FSEditSummary: Codable, Equatable, Sendable {
    public let path: String
    public let oldSha256: String
    public let newSha256: String
    public let byteCount: Int
    public let replacements: Int
}

/// Jailed atomic file write and optimistic-concurrency edit service for LaconIQ Corridor.
public final class FSMutationService: @unchecked Sendable {
    public static let maxWriteBytes = 64 * 1024 * 1024

    public let jail: PathJail
    public let approvalStore: ApprovalStoreProtocol
    public let autoApproveScopedWrites: Bool
    public let permissionLedger: PermissionGrantLedger?

    public init(
        jail: PathJail,
        approvalStore: ApprovalStoreProtocol,
        autoApproveScopedWrites: Bool = false,
        permissionLedger: PermissionGrantLedger? = nil
    ) {
        self.jail = jail
        self.approvalStore = approvalStore
        self.autoApproveScopedWrites = autoApproveScopedWrites
        self.permissionLedger = permissionLedger
    }

    private func isWriteCoveredByGrant(targetPath: String) throws -> Bool {
        if autoApproveScopedWrites { return true }
        guard let ledger = permissionLedger else { return false }
        return try ledger.hasActiveScopedWriteGrant(forTargetPath: targetPath)
    }

    public func writeFile(
        path: String,
        content: Data,
        append: Bool = false,
        sessionId: String = "default",
        approvalTicketId: String? = nil
    ) throws -> FSMutationResult<FSWriteSummary> {
        guard content.count <= Self.maxWriteBytes else {
            throw CommanderError.resourceCapExceeded("fs_write payload exceeds 64 MiB limit.")
        }
        try SecretFileDenylist.assertAllowed(path: path)
        let target = try jail.resolveForCreation(path)
        let existed = try Self.inspectExistingWriteTarget(target.fullTargetPath)

        let finalData: Data
        if append && existed {
            let existingData = (try? Data(contentsOf: URL(fileURLWithPath: target.fullTargetPath))) ?? Data()
            guard existingData.count + content.count <= Self.maxWriteBytes else {
                throw CommanderError.resourceCapExceeded("fs_write resulting file exceeds 64 MiB limit.")
            }
            var merged = Data()
            merged.reserveCapacity(existingData.count + content.count)
            merged.append(existingData)
            merged.append(content)
            finalData = merged
        } else {
            finalData = content
        }

        let contentSha = FSReadAndSearchService.sha256Hex(finalData)
        if !(try isWriteCoveredByGrant(targetPath: target.fullTargetPath)) {
            let decision = try CommanderTicketGate.evaluateOrCreateTicket(
                store: approvalStore,
                action: "fs_write",
                targetKey: target.fullTargetPath,
                role: "FSFile",
                arguments: ["content_sha256": contentSha, "mode": append ? "append" : "0600"],
                sessionId: sessionId,
                providedTicketId: approvalTicketId
            )
            if case .pendingTicket(let ticket) = decision { return .approvalRequired(ticket) }
        }

        _ = try Self.inspectExistingWriteTarget(target.fullTargetPath)
        try Self.writeTempAndAtomicSwap(
            data: finalData,
            parentDirPath: target.parentDirPath,
            destinationPath: target.fullTargetPath
        )
        return .executed(
            FSWriteSummary(path: target.fullTargetPath, byteCount: finalData.count, sha256: contentSha, created: !existed)
        )
    }

    public func editFile(
        path: String,
        oldText: String,
        newText: String,
        expectedSha256: String,
        replaceAll: Bool = false,
        sessionId: String = "default",
        approvalTicketId: String? = nil
    ) throws -> FSMutationResult<FSEditSummary> {
        guard !oldText.isEmpty else {
            throw ServiceError.invalidArgument(argument: "old_text", reason: "old_text cannot be empty.")
        }
        try SecretFileDenylist.assertAllowed(path: path)
        let resolved = try jail.resolveExisting(path, allowDirectory: false)

        let fd = open(resolved.realPath, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else {
            throw ServiceError.invalidArgument(argument: "path", reason: "Unable to open target file for editing.")
        }
        var holdsLock = false
        defer {
            if holdsLock { _ = flock(fd, LOCK_UN) }
            _ = close(fd)
        }

        if flock(fd, LOCK_EX | LOCK_NB) != 0 {
            throw CommanderError.fsSha256Mismatch("Target file is locked by a concurrent edit.")
        }
        holdsLock = true

        var fdStat = stat()
        guard fstat(fd, &fdStat) == 0,
              (fdStat.st_mode & S_IFMT) == S_IFREG,
              fdStat.st_nlink == 1 else {
            throw CommanderError.fsSpecialOrHardlinkDenied()
        }
        guard fdStat.st_size <= Int64(Self.maxWriteBytes) else {
            throw CommanderError.resourceCapExceeded("Target file exceeds 4 MiB edit limit.")
        }

        let liveData = try FileHandle(fileDescriptor: fd, closeOnDealloc: false).readToEnd() ?? Data()
        let liveSha = FSReadAndSearchService.sha256Hex(liveData)
        let normalizedExpected = expectedSha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard liveSha.lowercased() == normalizedExpected else {
            throw CommanderError.fsSha256Mismatch()
        }
        guard let liveText = String(data: liveData, encoding: .utf8) else {
            throw ServiceError.invalidArgument(argument: "path", reason: "Target file is not valid UTF-8 text.")
        }

        let editOutcome = try Self.applyTextEdit(in: liveText, oldText: oldText, newText: newText, replaceAll: replaceAll)
        let updatedData = Data(editOutcome.updated.utf8)
        guard updatedData.count <= Self.maxWriteBytes else {
            throw CommanderError.resourceCapExceeded("fs_edit payload exceeds 4 MiB limit.")
        }
        let newSha = FSReadAndSearchService.sha256Hex(updatedData)

        if !(try isWriteCoveredByGrant(targetPath: resolved.realPath)) {
            let decision = try CommanderTicketGate.evaluateOrCreateTicket(
                store: approvalStore,
                action: "fs_edit",
                targetKey: resolved.realPath,
                role: "FSFile",
                arguments: ["expected_sha256": liveSha, "new_sha256": newSha],
                sessionId: sessionId,
                providedTicketId: approvalTicketId
            )
            if case .pendingTicket(let ticket) = decision { return .approvalRequired(ticket) }
        }

        let parentDirPath = URL(fileURLWithPath: resolved.realPath).deletingLastPathComponent().path
        try Self.writeTempAndAtomicSwap(
            data: updatedData,
            parentDirPath: parentDirPath,
            destinationPath: resolved.realPath
        )
        return .executed(FSEditSummary(
            path: resolved.realPath,
            oldSha256: liveSha,
            newSha256: newSha,
            byteCount: updatedData.count,
            replacements: editOutcome.replacements
        ))
    }

    private static func inspectExistingWriteTarget(_ targetPath: String) throws -> Bool {
        var st = stat()
        if lstat(targetPath, &st) != 0 {
            if errno == ENOENT { return false }
            throw CommanderError.fsOutsideAllowRoot()
        }
        let kind = st.st_mode & S_IFMT
        if kind == S_IFLNK { throw CommanderError.fsOutsideAllowRoot("Refusing to write through symbolic link.") }
        if kind != S_IFREG || st.st_nlink != 1 {
            throw CommanderError.fsSpecialOrHardlinkDenied()
        }
        return true
    }

    private static func applyTextEdit(
        in source: String, oldText: String, newText: String, replaceAll: Bool
    ) throws -> (updated: String, replacements: Int) {
        var output = ""
        output.reserveCapacity(source.utf8.count)
        var cursor = source.startIndex
        var count = 0
        while cursor <= source.endIndex,
              let match = source.range(of: oldText, options: .literal, range: cursor..<source.endIndex) {
            count += 1
            if !replaceAll && count > 1 {
                throw ServiceError.invalidArgument(
                    argument: "old_text",
                    reason: "old_text matched multiple locations; set replace_all to true or supply unique context."
                )
            }
            output.append(contentsOf: source[cursor..<match.lowerBound])
            output.append(newText)
            cursor = match.upperBound
        }
        guard count > 0 else {
            throw ServiceError.invalidArgument(argument: "old_text", reason: "old_text not found in target file.")
        }
        output.append(contentsOf: source[cursor..<source.endIndex])
        return (output, count)
    }

    private static func writeTempAndAtomicSwap(
        data: Data, parentDirPath: String, destinationPath: String
    ) throws {
        let tempName = ".corridor-tmp-\(UUID().uuidString)"
        let tempPath = parentDirPath.hasSuffix("/") ? "\(parentDirPath)\(tempName)" : "\(parentDirPath)/\(tempName)"
        let tempFD = open(tempPath, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
        guard tempFD >= 0 else {
            throw ServiceError.invalidArgument(argument: "path", reason: "Unable to create temporary write file.")
        }
        var closed = false
        defer {
            if !closed { _ = close(tempFD) }
            _ = unlink(tempPath)
        }
        _ = fchmod(tempFD, mode_t(0o600))
        let handle = FileHandle(fileDescriptor: tempFD, closeOnDealloc: false)
        if !data.isEmpty { try handle.write(contentsOf: data) }
        try? handle.synchronize()
        _ = close(tempFD)
        closed = true
        guard rename(tempPath, destinationPath) == 0 else {
            throw ServiceError.invalidArgument(argument: "path", reason: "Failed atomic rename onto target file.")
        }
    }
}
