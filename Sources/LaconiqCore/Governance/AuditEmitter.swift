import Foundation
#if canImport(Darwin)
import Darwin
import CoreFoundation
#elseif canImport(Glibc)
import Glibc
#endif

// MARK: - Audit Event Types & Model

public enum AuditEventType: String, Codable, Sendable {
    case toolRequested = "tool.requested"
    case toolApproved = "tool.approved"
    case toolCompleted = "tool.completed"
    case toolFailed = "tool.failed"
}

public struct AuditEvent: Codable, Equatable, Sendable {
    public let eventId: String
    public let sequenceNumber: UInt64
    public let eventType: AuditEventType
    public let timestamp: Double
    public let timestampIso: String

    public let tenantId: String
    public let spaceId: String
    public let conversationId: String
    public let turnId: String
    public let runId: String
    public let agentId: String
    public let correlationId: String
    public let fencingToken: String?

    public let toolName: String
    public let action: String
    public let refId: String?
    public let targetDigest: String?
    public let argumentsDigest: String?
    public let outcome: String
    public let errorCode: String?
    public let executionTimeMs: Double?

    public let sanitizedSummary: [String: String]?
    public let previousEventHash: String
    public let eventHash: String

    public static let genesisHash = String(repeating: "0", count: 64)

    public static func computeEventHash(
        eventId: String,
        sequenceNumber: UInt64,
        eventType: AuditEventType,
        timestampIso: String,
        tenantId: String,
        spaceId: String,
        conversationId: String,
        turnId: String,
        runId: String,
        agentId: String,
        correlationId: String,
        toolName: String,
        action: String,
        targetDigest: String?,
        argumentsDigest: String?,
        outcome: String,
        errorCode: String?,
        previousEventHash: String
    ) -> String {
        let canonical = "\(eventId)|\(sequenceNumber)|\(eventType.rawValue)|\(timestampIso)|\(tenantId)|\(spaceId)|\(conversationId)|\(turnId)|\(runId)|\(agentId)|\(correlationId)|\(toolName)|\(action)|\(targetDigest ?? "")|\(argumentsDigest ?? "")|\(outcome)|\(errorCode ?? "")|\(previousEventHash)"
        return DigestEngine.sha256(canonical)
    }
}

// MARK: - Audit Errors

public enum AuditError: Error, LocalizedError, Equatable, Sendable {
    case lockAcquisitionFailed(Int32)
    case storagePermissionDenied(String)
    case fileOwnershipMismatch(expectedUid: UInt32, actualUid: UInt32)
    case serializationFailed(String)
    case logVerificationFailed(line: UInt64, reason: String)
    case auditWriteFailed(String)

    public var errorDescription: String? {
        switch self {
        case .lockAcquisitionFailed(let err):
            return "Failed to acquire POSIX lock on audit file (errno: \(err))."
        case .storagePermissionDenied(let p):
            return "Storage permission denied for audit path: \(p)."
        case .fileOwnershipMismatch(let exp, let act):
            return "Audit file ownership mismatch: expected UID \(exp), got \(act)."
        case .serializationFailed(let r):
            return "Audit event serialization failed: \(r)."
        case .logVerificationFailed(let line, let r):
            return "Audit log integrity check failed at line \(line): \(r)."
        case .auditWriteFailed(let r):
            return "Audit stream write failed: \(r)."
        }
    }
}

// MARK: - Audit Emitter Protocol

public protocol AuditEmitterProtocol: Sendable {
    @discardableResult
    func emit(
        eventType: AuditEventType,
        toolName: String,
        action: String,
        context: BrokerContext?,
        refId: String?,
        targetDigest: String?,
        arguments: [String: Any]?,
        outcome: String,
        errorCode: String?,
        executionTimeMs: Double?,
        sanitizedSummary: [String: String]?
    ) throws -> AuditEvent

    func verifyAuditLogIntegrity() throws -> (isValid: Bool, eventCount: Int, error: String?)
}

// MARK: - Audit Emitter Implementation

public final class AuditEmitter: AuditEmitterProtocol, @unchecked Sendable {
    public let auditFileURL: URL
    public let expectedUid: uid_t
    private let internalLock = NSLock()

    public init(auditFileURL: URL? = nil, expectedUid: uid_t = getuid()) throws {
        self.expectedUid = expectedUid
        if let url = auditFileURL {
            self.auditFileURL = url
        } else {
            let dir = CorridorIdentity.storageDirectoryURL()
            self.auditFileURL = dir.appendingPathComponent("audit.jsonl")
        }
        try Self.ensureDirectorySecurity(self.auditFileURL.deletingLastPathComponent(), expectedUid: expectedUid)
    }

    public func emit(
        eventType: AuditEventType,
        toolName: String,
        action: String,
        context: BrokerContext?,
        refId: String? = nil,
        targetDigest: String? = nil,
        arguments: [String: Any]? = nil,
        outcome: String,
        errorCode: String? = nil,
        executionTimeMs: Double? = nil,
        sanitizedSummary: [String: String]? = nil
    ) throws -> AuditEvent {
        internalLock.lock()
        defer { internalLock.unlock() }

        try Self.ensureDirectorySecurity(auditFileURL.deletingLastPathComponent(), expectedUid: expectedUid)

        // 1. Strict PII & Secret Scrubbing on arguments
        let argsDigest: String?
        var scrubbedArgs: [String: String] = [:]
        if let rawArgs = arguments, !rawArgs.isEmpty {
            scrubbedArgs = scrubArgumentsToSafeStrings(rawArgs)
            argsDigest = ApprovalTicket.computeArgumentsDigest(scrubbedArgs)
        } else {
            argsDigest = nil
        }

        // Build clean sanitized summary with zero secrets or raw trees
        var finalSummary: [String: String] = [:]
        if let userSummary = sanitizedSummary {
            for (k, v) in userSummary {
                finalSummary[k] = sanitizeSummaryValue(key: k, value: v)
            }
        }
        // Incorporate scrubbed argument summaries if not already present
        for (k, v) in scrubbedArgs {
            if finalSummary[k] == nil {
                finalSummary[k] = v
            }
        }
        let summaryToRecord: [String: String]? = finalSummary.isEmpty ? nil : finalSummary

        // 2. Open file with POSIX lock and mode 0600
        let path = auditFileURL.path
        let fd = open(path, O_RDWR | O_CREAT | O_APPEND, S_IRUSR | S_IWUSR)
        guard fd >= 0 else {
            throw AuditError.storagePermissionDenied("Failed to open audit file at '\(path)' (errno: \(errno))")
        }
        defer {
            flock(fd, LOCK_UN)
            close(fd)
        }

        fchmod(fd, 0o600)

        var fdStat = stat()
        guard fstat(fd, &fdStat) == 0 else {
            throw AuditError.storagePermissionDenied("Failed to stat audit file at '\(path)'")
        }
        guard (fdStat.st_mode & S_IFMT) == S_IFREG else {
            throw AuditError.storagePermissionDenied("Audit target is not a regular file at '\(path)'")
        }
        guard fdStat.st_uid == expectedUid else {
            throw AuditError.fileOwnershipMismatch(expectedUid: UInt32(expectedUid), actualUid: UInt32(fdStat.st_uid))
        }

        guard flock(fd, LOCK_EX) == 0 else {
            throw AuditError.lockAcquisitionFailed(errno)
        }

        // 3. Inspect last line to obtain sequence number and previous hash
        let (lastSeq, lastHash) = try readLastEventUnderLock(fd: fd)
        let nextSeq = (lastSeq == nil) ? 0 : (lastSeq! + 1)
        let prevHash = lastHash ?? AuditEvent.genesisHash

        let now = Date().timeIntervalSince1970
        let timestampIso = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: now))
        let eventId = UUID().uuidString

        let eventHash = AuditEvent.computeEventHash(
            eventId: eventId,
            sequenceNumber: nextSeq,
            eventType: eventType,
            timestampIso: timestampIso,
            tenantId: context?.tenantId ?? "system_operator",
            spaceId: context?.spaceId ?? "operator_space",
            conversationId: context?.conversationId ?? "operator_session",
            turnId: context?.turnId ?? "0",
            runId: context?.runId ?? "0",
            agentId: context?.agentId ?? "operator",
            correlationId: context?.correlationId ?? eventId,
            toolName: toolName,
            action: action,
            targetDigest: targetDigest,
            argumentsDigest: argsDigest,
            outcome: outcome,
            errorCode: errorCode,
            previousEventHash: prevHash
        )

        let event = AuditEvent(
            eventId: eventId,
            sequenceNumber: nextSeq,
            eventType: eventType,
            timestamp: now,
            timestampIso: timestampIso,
            tenantId: context?.tenantId ?? "system_operator",
            spaceId: context?.spaceId ?? "operator_space",
            conversationId: context?.conversationId ?? "operator_session",
            turnId: context?.turnId ?? "0",
            runId: context?.runId ?? "0",
            agentId: context?.agentId ?? "operator",
            correlationId: context?.correlationId ?? eventId,
            fencingToken: context?.fencingToken,
            toolName: toolName,
            action: action,
            refId: refId,
            targetDigest: targetDigest,
            argumentsDigest: argsDigest,
            outcome: outcome,
            errorCode: errorCode,
            executionTimeMs: executionTimeMs,
            sanitizedSummary: summaryToRecord,
            previousEventHash: prevHash,
            eventHash: eventHash
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(event) else {
            throw AuditError.serializationFailed("Failed to encode audit event")
        }

        var lineData = data
        lineData.append(0x0A) // LF delimiter

        let bytesWritten = lineData.withUnsafeBytes { rawPtr in
            write(fd, rawPtr.baseAddress, lineData.count)
        }
        guard bytesWritten == lineData.count else {
            throw AuditError.auditWriteFailed("Incomplete write to audit file: errno \(errno)")
        }

        fsync(fd)
        return event
    }

    // MARK: - Scrubbing & Sanitization Helpers

    private static let verbatimKeys: Set<String> = [
        "ref", "refid", "session", "session_id", "sessionid",
        "app", "action", "role", "skeleton", "headed",
        "max_depth", "maxdepth", "max_elements", "maxelements",
        "limit", "ticket_id", "ticketid", "approval_ticket", "approvalticket",
        "promptifneeded", "clear", "clearfirst", "clearexisting",
        "expected_role", "expectedrole", "operator_id", "operatorid",
        "combo", "identifier", "element_count", "elementcount",
        "status", "outcome", "error_code", "errorcode", "pid"
    ]

    private func scrubArgumentsToSafeStrings(_ args: [String: Any]) -> [String: String] {
        var scrubbed: [String: String] = [:]
        for (k, v) in args {
            scrubbed[k] = safeLogValue(key: k, value: v)
        }
        return scrubbed
    }

    /// Structural fields may be logged. Screen text and typed secrets never are.
    private func safeLogValue(key: String, value: Any) -> String {
        let lowerKey = key.lowercased()
        if isSensitiveKey(lowerKey) {
            return "[REDACTED]"
        }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return number.boolValue ? "true" : "false"
            }
            guard Self.verbatimKeys.contains(lowerKey) else { return "[REDACTED]" }
            return number.stringValue
        }
        if let flag = value as? Bool {
            return flag ? "true" : "false"
        }
        if let text = value as? String {
            guard Self.verbatimKeys.contains(lowerKey), text.count <= 256, !containsScreenDump(text) else {
                return "[REDACTED]"
            }
            return text
        }
        return "[REDACTED]"
    }

    private func isSensitiveKey(_ key: String) -> Bool {
        let sensitiveKeywords = [
            "text", "value", "secret", "token", "password", "passcode",
            "credential", "ssn", "api_key", "auth", "private",
            "title", "desc", "description", "label", "window",
            "content", "input", "query", "message", "checkpoint", "reason"
        ]
        return sensitiveKeywords.contains(where: { key.contains($0) })
    }

    private func containsScreenDump(_ value: String) -> Bool {
        value.contains("UIElementNode") || value.contains("\"children\":")
    }

    private func sanitizeSummaryValue(key: String, value: String) -> String {
        let lowerKey = key.lowercased()
        if isSensitiveKey(lowerKey) || containsScreenDump(value) {
            return "[REDACTED]"
        }
        guard Self.verbatimKeys.contains(lowerKey), value.count <= 256 else {
            return "[REDACTED]"
        }
        return value
    }

    // MARK: - Log Integrity Verification

    public func verifyAuditLogIntegrity() throws -> (isValid: Bool, eventCount: Int, error: String?) {
        internalLock.lock()
        defer { internalLock.unlock() }

        guard FileManager.default.fileExists(atPath: auditFileURL.path) else {
            return (true, 0, nil)
        }

        let data = try Data(contentsOf: auditFileURL)
        guard !data.isEmpty else { return (true, 0, nil) }

        guard let content = String(data: data, encoding: .utf8) else {
            return (false, 0, "Audit log file is not valid UTF-8.")
        }

        let lines = content.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        var expectedPrevHash = AuditEvent.genesisHash
        var count = 0

        for (index, line) in lines.enumerated() {
            guard let lineData = line.data(using: .utf8),
                  let event = try? JSONDecoder().decode(AuditEvent.self, from: lineData) else {
                return (false, count, "Malformed JSON at line \(index)")
            }

            if event.sequenceNumber != UInt64(index) {
                return (false, count, "Sequence gap at line \(index): expected \(index), got \(event.sequenceNumber)")
            }

            if event.previousEventHash != expectedPrevHash {
                return (false, count, "Hash chain broken at line \(index): expected \(expectedPrevHash), got \(event.previousEventHash)")
            }

            let recomputed = AuditEvent.computeEventHash(
                eventId: event.eventId,
                sequenceNumber: event.sequenceNumber,
                eventType: event.eventType,
                timestampIso: event.timestampIso,
                tenantId: event.tenantId,
                spaceId: event.spaceId,
                conversationId: event.conversationId,
                turnId: event.turnId,
                runId: event.runId,
                agentId: event.agentId,
                correlationId: event.correlationId,
                toolName: event.toolName,
                action: event.action,
                targetDigest: event.targetDigest,
                argumentsDigest: event.argumentsDigest,
                outcome: event.outcome,
                errorCode: event.errorCode,
                previousEventHash: event.previousEventHash
            )

            if recomputed != event.eventHash {
                return (false, count, "Tampered eventHash at line \(index): expected \(recomputed), got \(event.eventHash)")
            }

            expectedPrevHash = event.eventHash
            count += 1
        }

        return (true, count, nil)
    }

    private func readLastEventUnderLock(fd: Int32) throws -> (sequenceNumber: UInt64?, eventHash: String?) {
        let fileSize = lseek(fd, 0, SEEK_END)
        guard fileSize > 0 else { return (nil, nil) }

        // Read last 4KB
        let readLen = min(fileSize, 4096)
        lseek(fd, fileSize - readLen, SEEK_SET)
        var buffer = [UInt8](repeating: 0, count: Int(readLen))
        let bytesRead = read(fd, &buffer, buffer.count)
        guard bytesRead > 0 else { return (nil, nil) }

        guard let str = String(bytes: buffer.prefix(bytesRead), encoding: .utf8) else {
            return (nil, nil)
        }

        let lines = str.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard let lastLine = lines.last, let lineData = lastLine.data(using: .utf8),
              let event = try? JSONDecoder().decode(AuditEvent.self, from: lineData) else {
            return (nil, nil)
        }

        return (event.sequenceNumber, event.eventHash)
    }

    public static func ensureDirectorySecurity(_ url: URL, expectedUid: uid_t = getuid()) throws {
        let path = url.path
        let fm = FileManager.default

        if !fm.fileExists(atPath: path) {
            do {
                try fm.createDirectory(at: url, withIntermediateDirectories: true, attributes: [
                    .posixPermissions: 0o700
                ])
            } catch {
                throw AuditError.storagePermissionDenied("Directory creation failed: \(error.localizedDescription)")
            }
        }

        var statBuf = stat()
        guard lstat(path, &statBuf) == 0 else {
            throw AuditError.storagePermissionDenied("Directory stat failed: \(path)")
        }
        if (statBuf.st_mode & S_IFMT) == S_IFLNK {
            throw AuditError.storagePermissionDenied("Directory is a symbolic link: \(path)")
        }
        guard statBuf.st_uid == expectedUid else {
            throw AuditError.fileOwnershipMismatch(expectedUid: UInt32(expectedUid), actualUid: UInt32(statBuf.st_uid))
        }
    }
}
