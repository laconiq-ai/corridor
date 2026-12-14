import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// MARK: - ApprovalStore Implementation

public final class ApprovalStore: ApprovalStoreProtocol, @unchecked Sendable {
    public let baseDirectory: URL
    public let defaultTTL: TimeInterval
    private let observerLock = NSLock()
    private var onTicketCreatedHandler: (@Sendable (ApprovalTicket) -> Void)?

    public func setOnTicketCreated(_ handler: (@Sendable (ApprovalTicket) -> Void)?) {
        observerLock.lock()
        self.onTicketCreatedHandler = handler
        observerLock.unlock()
    }

    public init(baseDirectory: URL? = nil, defaultTTL: TimeInterval = CorridorIdentity.expiryWindow) throws {
        self.defaultTTL = max(0.0, defaultTTL)
        if let base = baseDirectory {
            self.baseDirectory = base
        } else {
            let uid = getuid()
            self.baseDirectory = CorridorIdentity.storageDirectoryURL(uid: uid)
                .appendingPathComponent("approvals", isDirectory: true)
        }
        try Self.ensureDirectorySecurity(self.baseDirectory)
    }

    // MARK: - Path & ID Validation

    public static func validateTicketId(_ ticketId: String) throws {
        guard !ticketId.isEmpty else {
            throw ApprovalError.serializationError(ticketId: ticketId, reason: "Ticket ID cannot be empty.")
        }
        guard ticketId.count <= 64 else {
            throw ApprovalError.serializationError(ticketId: ticketId, reason: "Ticket ID exceeds maximum length of 64 characters.")
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        if ticketId.rangeOfCharacter(from: allowed.inverted) != nil {
            throw ApprovalError.serializationError(ticketId: ticketId, reason: "Path traversal or illegal characters detected in ticket ID: '\(ticketId)'.")
        }
    }

    public func ticketFilePath(_ ticketId: String) throws -> String {
        try Self.validateTicketId(ticketId)
        return baseDirectory.appendingPathComponent("ticket-\(ticketId).json").path
    }

    // MARK: - 1. Create Ticket (Turn 1)

    public func createTicket(
        action: String,
        locator: ElementLocator,
        arguments: [String: String] = [:],
        metadata: [String: String] = [:],
        sessionId: String = "default",
        callerId: String? = nil,
        spaceId: String? = nil
    ) throws -> ApprovalTicket {
        try Self.ensureDirectorySecurity(baseDirectory)

        let targetDigest = ApprovalTicket.computeTargetDigest(locator: locator)
        let argumentsDigest = ApprovalTicket.computeArgumentsDigest(arguments)
        let now = Date().timeIntervalSince1970

        var meta = metadata
        meta["createdAtIso"] = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: now))
        meta["createdPid"] = String(ProcessInfo.processInfo.processIdentifier)
        meta["sessionId"] = sessionId
        if let caller = callerId { meta["callerId"] = caller }
        if let sp = spaceId { meta["spaceId"] = sp }

        let ticketExpiresAt = now + defaultTTL
        let storedLocator = locator.withExpiresAt(max(locator.expiresAt, ticketExpiresAt))
        let ticket = ApprovalTicket(
            ticketId: UUID().uuidString,
            action: action,
            targetDigest: targetDigest,
            argumentsDigest: argumentsDigest,
            refId: storedLocator.refId,
            locator: storedLocator,
            status: .pending,
            createdAt: now,
            expiresAt: ticketExpiresAt,
            sessionId: sessionId,
            callerId: callerId,
            spaceId: spaceId,
            metadata: meta
        )

        let path = try ticketFilePath(ticket.ticketId)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(ticket)

        // Atomic write via temp file + rename in 0700 dir
        let tempPath = "\(path).tmp.\(UUID().uuidString)"
        let fd = open(tempPath, O_WRONLY | O_CREAT | O_EXCL, S_IRUSR | S_IWUSR)
        guard fd >= 0 else {
            throw ApprovalError.storagePermissionDenied(path: tempPath, reason: "Failed to create temp ticket file (errno: \(errno)).")
        }

        fchmod(fd, 0o600)

        var fdStat = stat()
        if fstat(fd, &fdStat) == 0 {
            let currentUid = getuid()
            guard fdStat.st_uid == currentUid else {
                close(fd)
                unlink(tempPath)
                throw ApprovalError.storageDirectoryOwnershipMismatch(
                    path: tempPath,
                    expectedUid: UInt32(currentUid),
                    actualUid: UInt32(fdStat.st_uid)
                )
            }
        }

        let writeResult = data.withUnsafeBytes { rawPtr in
            write(fd, rawPtr.baseAddress, data.count)
        }
        guard writeResult == data.count else {
            close(fd)
            unlink(tempPath)
            throw ApprovalError.storagePermissionDenied(path: tempPath, reason: "Failed to write complete data to '\(tempPath)': errno \(errno)")
        }

        fsync(fd)
        close(fd)

        guard rename(tempPath, path) == 0 else {
            unlink(tempPath)
            throw ApprovalError.storagePermissionDenied(path: path, reason: "Failed to commit ticket file (errno: \(errno)).")
        }

        chmod(path, 0o600)
        observerLock.lock()
        let observer = onTicketCreatedHandler
        observerLock.unlock()
        observer?(ticket)
        return ticket
    }

    // MARK: - 2. Get Ticket

    public func getTicket(ticketId: String) throws -> ApprovalTicket? {
        let path = try ticketFilePath(ticketId)
        guard FileManager.default.fileExists(atPath: path) else { return nil }

        var statBuf = stat()
        guard lstat(path, &statBuf) == 0 else { return nil }
        if (statBuf.st_mode & S_IFMT) == S_IFLNK {
            throw ApprovalError.storagePermissionDenied(path: path, reason: "Ticket file is a symbolic link.")
        }
        guard statBuf.st_uid == getuid() else {
            throw ApprovalError.storageDirectoryOwnershipMismatch(path: path, expectedUid: UInt32(getuid()), actualUid: UInt32(statBuf.st_uid))
        }

        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        var ticket = try JSONDecoder().decode(ApprovalTicket.self, from: data)

        // Evaluate expiration dynamically
        if ticket.status == .pending && ticket.isExpired {
            ticket.status = .expired
        }
        return ticket
    }

    // MARK: - 3. Approve Ticket (Operator/Broker Decision)

    public func approveTicket(ticketId: String, approvedBy: String? = nil) throws -> ApprovalTicket {
        let path = try ticketFilePath(ticketId)
        guard FileManager.default.fileExists(atPath: path) else {
            throw ApprovalError.ticketNotFound(ticketId: ticketId)
        }

        return try withExclusiveFileLock(filePath: path, ticketId: ticketId) { fd in
            var ticket = try readTicket(from: fd, ticketId: ticketId)

            guard ticket.status == .pending else {
                throw ApprovalError.invalidStatusTransition(ticketId: ticketId, from: ticket.status, to: .approved)
            }
            guard !ticket.isExpired else {
                ticket.status = .expired
                try writeTicket(ticket, to: fd)
                throw ApprovalError.ticketExpired(ticketId: ticketId, expiresAt: ticket.expiresAt)
            }

            var meta = ticket.metadata
            meta["approvedAt"] = String(Date().timeIntervalSince1970)
            if let approver = approvedBy { meta["approvedBy"] = approver }

            let updatedTicket = ApprovalTicket(
                ticketId: ticket.ticketId,
                action: ticket.action,
                targetDigest: ticket.targetDigest,
                argumentsDigest: ticket.argumentsDigest,
                refId: ticket.refId,
                locator: ticket.locator,
                status: .approved,
                createdAt: ticket.createdAt,
                expiresAt: ticket.expiresAt,
                sessionId: ticket.sessionId,
                callerId: ticket.callerId,
                spaceId: ticket.spaceId,
                metadata: meta,
                approvedBy: approvedBy,
                rejectedBy: ticket.rejectedBy,
                rejectionReason: ticket.rejectionReason
            )

            try writeTicket(updatedTicket, to: fd)
            return updatedTicket
        }
    }

    // MARK: - 4. Reject Ticket

    public func rejectTicket(ticketId: String, rejectedBy: String? = nil, reason: String? = nil) throws -> ApprovalTicket {
        let path = try ticketFilePath(ticketId)
        guard FileManager.default.fileExists(atPath: path) else {
            throw ApprovalError.ticketNotFound(ticketId: ticketId)
        }

        return try withExclusiveFileLock(filePath: path, ticketId: ticketId) { fd in
            let ticket = try readTicket(from: fd, ticketId: ticketId)

            guard ticket.status == .pending else {
                throw ApprovalError.invalidStatusTransition(ticketId: ticketId, from: ticket.status, to: .rejected)
            }

            var meta = ticket.metadata
            meta["rejectedAt"] = String(Date().timeIntervalSince1970)
            if let rejector = rejectedBy { meta["rejectedBy"] = rejector }
            if let r = reason { meta["rejectionReason"] = r }

            let updatedTicket = ApprovalTicket(
                ticketId: ticket.ticketId,
                action: ticket.action,
                targetDigest: ticket.targetDigest,
                argumentsDigest: ticket.argumentsDigest,
                refId: ticket.refId,
                locator: ticket.locator,
                status: .rejected,
                createdAt: ticket.createdAt,
                expiresAt: ticket.expiresAt,
                sessionId: ticket.sessionId,
                callerId: ticket.callerId,
                spaceId: ticket.spaceId,
                metadata: meta,
                approvedBy: ticket.approvedBy,
                rejectedBy: rejectedBy,
                rejectionReason: reason
            )

            try writeTicket(updatedTicket, to: fd)
            return updatedTicket
        }
    }

    // MARK: - 5. Consume Ticket (Turn 2 Atomic Transition & Replay Lock)

    public func consumeTicket(ticketId: String) throws -> ApprovalTicket {
        let path = try ticketFilePath(ticketId)
        guard FileManager.default.fileExists(atPath: path) else {
            throw ApprovalError.ticketNotFound(ticketId: ticketId)
        }

        return try withExclusiveFileLock(filePath: path, ticketId: ticketId) { fd in
            var ticket = try readTicket(from: fd, ticketId: ticketId)

            // Strict status validation
            switch ticket.status {
            case .consumed:
                let consumedAt = ticket.metadata["consumedAt"].flatMap(Double.init)
                throw ApprovalError.ticketAlreadyConsumed(ticketId: ticketId, consumedAt: consumedAt)
            case .expired:
                throw ApprovalError.ticketExpired(ticketId: ticketId, expiresAt: ticket.expiresAt)
            case .rejected:
                throw ApprovalError.ticketRejected(ticketId: ticketId, reason: ticket.rejectionReason ?? ticket.metadata["rejectionReason"])
            case .invalidated:
                throw ApprovalError.ticketInvalidated(ticketId: ticketId, reason: ticket.metadata["invalidationReason"] ?? "Unverified target")
            case .pending:
                throw ApprovalError.ticketNotApproved(ticketId: ticketId, currentStatus: .pending)
            case .approved:
                break // Allowed transition
            }

            // Expiration check
            if ticket.isExpired {
                ticket.status = .expired
                try writeTicket(ticket, to: fd)
                throw ApprovalError.ticketExpired(ticketId: ticketId, expiresAt: ticket.expiresAt)
            }

            // Target digest tamper check
            let liveComputedDigest = ApprovalTicket.computeTargetDigest(locator: ticket.locator)
            guard liveComputedDigest == ticket.targetDigest else {
                ticket.status = .invalidated
                var meta = ticket.metadata
                meta["invalidationReason"] = "Tampered target digest"
                let invalidatedTicket = ApprovalTicket(
                    ticketId: ticket.ticketId,
                    action: ticket.action,
                    targetDigest: ticket.targetDigest,
                    argumentsDigest: ticket.argumentsDigest,
                    refId: ticket.refId,
                    locator: ticket.locator,
                    status: .invalidated,
                    createdAt: ticket.createdAt,
                    expiresAt: ticket.expiresAt,
                    sessionId: ticket.sessionId,
                    callerId: ticket.callerId,
                    spaceId: ticket.spaceId,
                    metadata: meta,
                    approvedBy: ticket.approvedBy,
                    rejectedBy: ticket.rejectedBy,
                    rejectionReason: ticket.rejectionReason
                )
                try writeTicket(invalidatedTicket, to: fd)
                throw ApprovalError.tamperedTargetDigest(ticketId: ticketId, expected: ticket.targetDigest, actual: liveComputedDigest)
            }

            // Atomically mark consumed
            var meta = ticket.metadata
            meta["consumedAt"] = String(Date().timeIntervalSince1970)
            meta["consumedByPid"] = String(ProcessInfo.processInfo.processIdentifier)

            let consumedTicket = ApprovalTicket(
                ticketId: ticket.ticketId,
                action: ticket.action,
                targetDigest: ticket.targetDigest,
                argumentsDigest: ticket.argumentsDigest,
                refId: ticket.refId,
                locator: ticket.locator,
                status: .consumed,
                createdAt: ticket.createdAt,
                expiresAt: ticket.expiresAt,
                sessionId: ticket.sessionId,
                callerId: ticket.callerId,
                spaceId: ticket.spaceId,
                metadata: meta,
                approvedBy: ticket.approvedBy,
                rejectedBy: ticket.rejectedBy,
                rejectionReason: ticket.rejectionReason
            )

            try writeTicket(consumedTicket, to: fd)
            return consumedTicket
        }
    }

    // MARK: - 6. Invalidate Ticket

    public func invalidateTicket(ticketId: String, reason: String) throws -> ApprovalTicket {
        let path = try ticketFilePath(ticketId)
        guard FileManager.default.fileExists(atPath: path) else {
            throw ApprovalError.ticketNotFound(ticketId: ticketId)
        }

        return try withExclusiveFileLock(filePath: path, ticketId: ticketId) { fd in
            let ticket = try readTicket(from: fd, ticketId: ticketId)
            var meta = ticket.metadata
            meta["invalidatedAt"] = String(Date().timeIntervalSince1970)
            meta["invalidationReason"] = reason

            let invalidatedTicket = ApprovalTicket(
                ticketId: ticket.ticketId,
                action: ticket.action,
                targetDigest: ticket.targetDigest,
                argumentsDigest: ticket.argumentsDigest,
                refId: ticket.refId,
                locator: ticket.locator,
                status: .invalidated,
                createdAt: ticket.createdAt,
                expiresAt: ticket.expiresAt,
                sessionId: ticket.sessionId,
                callerId: ticket.callerId,
                spaceId: ticket.spaceId,
                metadata: meta,
                approvedBy: ticket.approvedBy,
                rejectedBy: ticket.rejectedBy,
                rejectionReason: reason
            )

            try writeTicket(invalidatedTicket, to: fd)
            return invalidatedTicket
        }
    }

    // MARK: - 7. List & Purge

    public func listTickets(status: TicketStatus? = nil) throws -> [ApprovalTicket] {
        try Self.ensureDirectorySecurity(baseDirectory)
        let files = (try? FileManager.default.contentsOfDirectory(at: baseDirectory, includingPropertiesForKeys: nil)) ?? []
        var tickets: [ApprovalTicket] = []

        for file in files where file.lastPathComponent.hasPrefix("ticket-") && file.pathExtension == "json" {
            if let data = try? Data(contentsOf: file),
               let ticket = try? JSONDecoder().decode(ApprovalTicket.self, from: data) {
                if let filterStatus = status {
                    if ticket.status == filterStatus {
                        tickets.append(ticket)
                    }
                } else {
                    tickets.append(ticket)
                }
            }
        }
        return tickets.sorted(by: { $0.createdAt < $1.createdAt })
    }

    public func purgeExpiredTickets() throws -> Int {
        try Self.ensureDirectorySecurity(baseDirectory)
        let files = (try? FileManager.default.contentsOfDirectory(at: baseDirectory, includingPropertiesForKeys: nil)) ?? []
        var purged = 0
        let now = Date().timeIntervalSince1970

        for file in files where file.lastPathComponent.hasPrefix("ticket-") && file.pathExtension == "json" {
            if let data = try? Data(contentsOf: file),
               let ticket = try? JSONDecoder().decode(ApprovalTicket.self, from: data) {
                if ticket.expiresAt < now {
                    try? FileManager.default.removeItem(at: file)
                    purged += 1
                }
            }
        }
        return purged
    }

    // MARK: - Internal File Locking & I/O Helpers

    private func withExclusiveFileLock<T>(filePath: String, ticketId: String, block: (Int32) throws -> T) throws -> T {
        var statBuf = stat()
        guard lstat(filePath, &statBuf) == 0 else {
            throw ApprovalError.ticketNotFound(ticketId: ticketId)
        }
        if (statBuf.st_mode & S_IFMT) == S_IFLNK {
            throw ApprovalError.storagePermissionDenied(path: filePath, reason: "Ticket file is a symbolic link.")
        }
        let currentUid = getuid()
        guard statBuf.st_uid == currentUid else {
            throw ApprovalError.storageDirectoryOwnershipMismatch(path: filePath, expectedUid: UInt32(currentUid), actualUid: UInt32(statBuf.st_uid))
        }

        let fd = open(filePath, O_RDWR)
        guard fd >= 0 else {
            if errno == ENOENT {
                throw ApprovalError.ticketNotFound(ticketId: ticketId)
            }
            throw ApprovalError.lockAcquisitionFailed(ticketId: ticketId, errno: errno)
        }
        defer {
            flock(fd, LOCK_UN)
            close(fd)
        }

        // Acquire blocking exclusive POSIX lock
        let lockRes = flock(fd, LOCK_EX)
        guard lockRes == 0 else {
            throw ApprovalError.lockAcquisitionFailed(ticketId: ticketId, errno: errno)
        }

        return try block(fd)
    }

    private func readTicket(from fd: Int32, ticketId: String) throws -> ApprovalTicket {
        lseek(fd, 0, SEEK_SET)
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let bytesRead = read(fd, &buffer, buffer.count)
            if bytesRead <= 0 { break }
            data.append(buffer, count: bytesRead)
        }
        guard !data.isEmpty else {
            throw ApprovalError.serializationError(ticketId: ticketId, reason: "Ticket file was empty.")
        }
        do {
            return try JSONDecoder().decode(ApprovalTicket.self, from: data)
        } catch {
            throw ApprovalError.serializationError(ticketId: ticketId, reason: error.localizedDescription)
        }
    }

    private func writeTicket(_ ticket: ApprovalTicket, to fd: Int32) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data: Data
        do {
            data = try encoder.encode(ticket)
        } catch {
            throw ApprovalError.serializationError(ticketId: ticket.ticketId, reason: error.localizedDescription)
        }

        ftruncate(fd, 0)
        lseek(fd, 0, SEEK_SET)
        let writeResult = data.withUnsafeBytes { rawPtr in
            write(fd, rawPtr.baseAddress, data.count)
        }
        guard writeResult == data.count else {
            throw ApprovalError.storagePermissionDenied(path: "fd:\(fd)", reason: "Failed to write complete data: errno \(errno)")
        }
        fsync(fd)
    }

    public static func ensureDirectorySecurity(_ url: URL) throws {
        let path = url.path
        let fm = FileManager.default

        if !fm.fileExists(atPath: path) {
            try fm.createDirectory(at: url, withIntermediateDirectories: true, attributes: [
                .posixPermissions: 0o700
            ])
        }

        var statBuf = stat()
        guard lstat(path, &statBuf) == 0 else {
            throw ApprovalError.storagePermissionDenied(path: path, reason: "Failed to stat base directory (errno: \(errno)).")
        }

        if (statBuf.st_mode & S_IFMT) == S_IFLNK {
            throw ApprovalError.storagePermissionDenied(path: path, reason: "Directory is a symbolic link.")
        }
        guard (statBuf.st_mode & S_IFMT) == S_IFDIR else {
            throw ApprovalError.storagePermissionDenied(path: path, reason: "Path is not a directory.")
        }

        let currentUid = getuid()
        guard statBuf.st_uid == currentUid else {
            throw ApprovalError.storageDirectoryOwnershipMismatch(
                path: path,
                expectedUid: UInt32(currentUid),
                actualUid: UInt32(statBuf.st_uid)
            )
        }

        // Enforce 0700 permissions
        let mode = UInt16(statBuf.st_mode & 0o777)
        if mode != 0o700 {
            chmod(path, S_IRWXU)
        }
    }
}
