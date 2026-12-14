import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// MARK: - Pure Swift SHA-256 Digest Engine (RFC 6234)
// Zero Apple framework imports (no CryptoKit, no CoreGraphics, no AppKit).

public enum DigestEngine: Sendable {
    private static let k: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
    ]

    public static func sha256(_ input: String) -> String {
        sha256(bytes: Array(input.utf8))
    }

    public static func sha256(_ data: Data) -> String {
        sha256(bytes: [UInt8](data))
    }

    public static func sha256(bytes: [UInt8]) -> String {
        var message = bytes
        let bitLength = UInt64(bytes.count) * 8

        // Step 1: Append '1' bit (0x80)
        message.append(0x80)

        // Step 2: Pad with 0x00 until length % 64 == 56
        while (message.count % 64) != 56 {
            message.append(0x00)
        }

        // Step 3: Append 64-bit big-endian length
        for i in (0..<8).reversed() {
            message.append(UInt8((bitLength >> (i * 8)) & 0xff))
        }

        // Initial hash state
        var h0: UInt32 = 0x6a09e667
        var h1: UInt32 = 0xbb67ae85
        var h2: UInt32 = 0x3c6ef372
        var h3: UInt32 = 0xa54ff53a
        var h4: UInt32 = 0x510e527f
        var h5: UInt32 = 0x9b05688c
        var h6: UInt32 = 0x1f83d9ab
        var h7: UInt32 = 0x5be0cd19

        // Process 512-bit (64-byte) blocks
        var w = [UInt32](repeating: 0, count: 64)
        let blockCount = message.count / 64

        for b in 0..<blockCount {
            let offset = b * 64
            for t in 0..<16 {
                let idx = offset + (t * 4)
                w[t] = (UInt32(message[idx]) << 24) |
                       (UInt32(message[idx + 1]) << 16) |
                       (UInt32(message[idx + 2]) << 8) |
                        UInt32(message[idx + 3])
            }

            for t in 16..<64 {
                let s0 = rightRotate(w[t - 15], 7) ^ rightRotate(w[t - 15], 18) ^ (w[t - 15] >> 3)
                let s1 = rightRotate(w[t - 2], 17) ^ rightRotate(w[t - 2], 19) ^ (w[t - 2] >> 10)
                w[t] = w[t - 16] &+ s0 &+ w[t - 7] &+ s1
            }

            var a = h0
            var b_reg = h1
            var c = h2
            var d = h3
            var e = h4
            var f = h5
            var g = h6
            var h = h7

            for t in 0..<64 {
                let s1 = rightRotate(e, 6) ^ rightRotate(e, 11) ^ rightRotate(e, 25)
                let ch = (e & f) ^ (~e & g)
                let temp1 = h &+ s1 &+ ch &+ k[t] &+ w[t]
                let s0 = rightRotate(a, 2) ^ rightRotate(a, 13) ^ rightRotate(a, 22)
                let maj = (a & b_reg) ^ (a & c) ^ (b_reg & c)
                let temp2 = s0 &+ maj

                h = g
                g = f
                f = e
                e = d &+ temp1
                d = c
                c = b_reg
                b_reg = a
                a = temp1 &+ temp2
            }

            h0 = h0 &+ a
            h1 = h1 &+ b_reg
            h2 = h2 &+ c
            h3 = h3 &+ d
            h4 = h4 &+ e
            h5 = h5 &+ f
            h6 = h6 &+ g
            h7 = h7 &+ h
        }

        return String(format: "%08x%08x%08x%08x%08x%08x%08x%08x", h0, h1, h2, h3, h4, h5, h6, h7)
    }

    @inline(__always)
    private static func rightRotate(_ value: UInt32, _ count: UInt32) -> UInt32 {
        (value >> count) | (value << (32 - count))
    }
}

// MARK: - Ticket Status Enumeration

public enum TicketStatus: String, Codable, Equatable, Sendable {
    case pending        // Initial state created in Turn 1, waiting for operator/broker decision
    case approved       // Granted by operator/broker out-of-turn
    case consumed       // Atomically acquired and executed in Turn 2 (Terminal state)
    case rejected       // Explicitly rejected by operator/broker (Terminal state)
    case expired        // TTL elapsed prior to execution (Terminal state)
    case invalidated    // Target element mutated or unverified at execution time (Terminal state)
}

// MARK: - Approval Ticket Model

public struct ApprovalTicket: Codable, Equatable, Sendable {
    public let ticketId: String
    public let action: String
    public let targetDigest: String
    public let argumentsDigest: String
    public let refId: String
    /// Embedded full locator for complete self-containment across session boundaries
    public let locator: ElementLocator
    public var status: TicketStatus
    public let createdAt: Double
    public let expiresAt: Double
    public let sessionId: String
    public let callerId: String?
    public let spaceId: String?
    public let metadata: [String: String]
    public var approvedBy: String?
    public var rejectedBy: String?
    public var rejectionReason: String?

    public var isExpired: Bool {
        Date().timeIntervalSince1970 > expiresAt
    }

    public init(
        ticketId: String = UUID().uuidString,
        action: String,
        targetDigest: String,
        argumentsDigest: String = "",
        refId: String,
        locator: ElementLocator,
        status: TicketStatus = .pending,
        createdAt: Double = Date().timeIntervalSince1970,
        expiresAt: Double? = nil,
        sessionId: String = "default",
        callerId: String? = nil,
        spaceId: String? = nil,
        metadata: [String: String] = [:],
        approvedBy: String? = nil,
        rejectedBy: String? = nil,
        rejectionReason: String? = nil
    ) {
        self.ticketId = ticketId
        self.action = action
        self.targetDigest = targetDigest
        self.argumentsDigest = argumentsDigest
        self.refId = refId
        self.locator = locator
        self.status = status
        self.createdAt = createdAt
        self.expiresAt = expiresAt ?? (createdAt + CorridorIdentity.expiryWindow)
        self.sessionId = sessionId
        self.callerId = callerId
        self.spaceId = spaceId
        self.metadata = metadata
        self.approvedBy = approvedBy
        self.rejectedBy = rejectedBy
        self.rejectionReason = rejectionReason
    }

    enum CodingKeys: String, CodingKey {
        case ticketId
        case action
        case targetDigest
        case argumentsDigest
        case refId
        case locator
        case status
        case createdAt
        case expiresAt
        case sessionId
        case callerId
        case spaceId
        case metadata
        case approvedBy
        case rejectedBy
        case rejectionReason
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.ticketId = try container.decode(String.self, forKey: .ticketId)
        self.action = try container.decode(String.self, forKey: .action)
        self.targetDigest = try container.decode(String.self, forKey: .targetDigest)
        self.argumentsDigest = try container.decodeIfPresent(String.self, forKey: .argumentsDigest) ?? ""
        self.refId = try container.decode(String.self, forKey: .refId)
        self.locator = try container.decode(ElementLocator.self, forKey: .locator)
        self.status = try container.decode(TicketStatus.self, forKey: .status)
        self.createdAt = try container.decode(Double.self, forKey: .createdAt)
        self.expiresAt = try container.decode(Double.self, forKey: .expiresAt)
        self.sessionId = try container.decodeIfPresent(String.self, forKey: .sessionId) ?? "default"
        self.callerId = try container.decodeIfPresent(String.self, forKey: .callerId)
        self.spaceId = try container.decodeIfPresent(String.self, forKey: .spaceId)
        self.metadata = try container.decodeIfPresent([String: String].self, forKey: .metadata) ?? [:]
        self.approvedBy = try container.decodeIfPresent(String.self, forKey: .approvedBy)
        self.rejectedBy = try container.decodeIfPresent(String.self, forKey: .rejectedBy)
        self.rejectionReason = try container.decodeIfPresent(String.self, forKey: .rejectionReason)
    }

    /// Computes the cryptographic target digest directly from the embedded locator's canonical target string.
    public static func computeTargetDigest(locator: ElementLocator) -> String {
        DigestEngine.sha256(locator.canonicalTargetString)
    }

    /// Computes the cryptographic arguments digest from a key-value argument dictionary.
    public static func computeArgumentsDigest(_ arguments: [String: String]) -> String {
        if arguments.isEmpty { return "" }
        let canonical = arguments.keys.sorted().map { "\($0)=\(arguments[$0] ?? "")" }.joined(separator: "&")
        return DigestEngine.sha256(canonical)
    }
}

// MARK: - Approval Errors

public enum ApprovalError: Error, Equatable, LocalizedError, Codable, Sendable {
    case ticketNotFound(ticketId: String)
    case ticketAlreadyExists(ticketId: String)
    case ticketAlreadyConsumed(ticketId: String, consumedAt: Double?)
    case ticketExpired(ticketId: String, expiresAt: Double)
    case ticketRejected(ticketId: String, reason: String?)
    case ticketInvalidated(ticketId: String, reason: String)
    case ticketNotApproved(ticketId: String, currentStatus: TicketStatus)
    case invalidStatusTransition(ticketId: String, from: TicketStatus, to: TicketStatus)
    case tamperedTargetDigest(ticketId: String, expected: String, actual: String)
    case tamperedArgumentsDigest(ticketId: String, expected: String, actual: String)
    case actionMismatch(ticketId: String, expected: String, actual: String)
    case targetMismatch(ticketId: String, expectedRefId: String, actualRefId: String)
    case sessionScopeMismatch(ticketId: String, expectedSession: String, actualSession: String)
    case callerScopeMismatch(ticketId: String, expectedCaller: String, actualCaller: String)
    case spaceScopeMismatch(ticketId: String, expectedSpace: String, actualSpace: String)
    case lockAcquisitionFailed(ticketId: String, errno: Int32)
    case storagePermissionDenied(path: String, reason: String)
    case storageDirectoryOwnershipMismatch(path: String, expectedUid: UInt32, actualUid: UInt32)
    case serializationError(ticketId: String, reason: String)
    case targetVerificationFailed(ticketId: String, reason: String, status: String)

    public var errorDescription: String? {
        switch self {
        case .ticketNotFound(let id):
            return "TICKET_NOT_FOUND: Approval ticket '\(id)' does not exist."
        case .ticketAlreadyExists(let id):
            return "TICKET_ALREADY_EXISTS: Approval ticket '\(id)' already exists."
        case .ticketAlreadyConsumed(let id, let at):
            let atStr = at.map { " at timestamp \($0)" } ?? ""
            return "TICKET_ALREADY_CONSUMED: Approval ticket '\(id)' has already been consumed\(atStr). Replay rejected."
        case .ticketExpired(let id, let exp):
            return "TICKET_EXPIRED: Approval ticket '\(id)' expired at \(exp). Action must be re-authorized."
        case .ticketRejected(let id, let r):
            return "TICKET_REJECTED: Approval ticket '\(id)' was rejected: \(r ?? "No reason given")."
        case .ticketInvalidated(let id, let r):
            return "TICKET_INVALIDATED: Approval ticket '\(id)' was invalidated: \(r)."
        case .ticketNotApproved(let id, let cur):
            return "TICKET_NOT_APPROVED: Approval ticket '\(id)' cannot be executed because status is '\(cur.rawValue)'. Approval is required."
        case .invalidStatusTransition(let id, let f, let t):
            return "INVALID_STATUS_TRANSITION: Cannot transition ticket '\(id)' from '\(f.rawValue)' to '\(t.rawValue)'."
        case .tamperedTargetDigest(let id, let exp, let act):
            return "TAMPERED_TARGET_DIGEST: Target digest mismatch for ticket '\(id)'. Expected: \(exp), computed: \(act)."
        case .tamperedArgumentsDigest(let id, let exp, let act):
            return "TAMPERED_ARGUMENTS_DIGEST: Arguments digest mismatch for ticket '\(id)'. Expected: \(exp), computed: \(act)."
        case .actionMismatch(let id, let exp, let act):
            return "ACTION_MISMATCH: Ticket '\(id)' was authorized for action '\(act)', but execution requested '\(exp)'. Re-authorization required before consumption."
        case .targetMismatch(let id, let exp, let act):
            return "TARGET_MISMATCH: Ticket '\(id)' was bound to target ref '\(act)', but execution requested '\(exp)'."
        case .sessionScopeMismatch(let id, let exp, let act):
            return "SESSION_SCOPE_MISMATCH: Ticket '\(id)' belongs to session '\(act)', but execution requested under session '\(exp)'."
        case .callerScopeMismatch(let id, let exp, let act):
            return "CALLER_SCOPE_MISMATCH: Ticket '\(id)' was requested by caller '\(act)', but execution attempted by '\(exp)'."
        case .spaceScopeMismatch(let id, let exp, let act):
            return "SPACE_SCOPE_MISMATCH: Ticket '\(id)' belongs to space '\(act)', but execution attempted under space '\(exp)'."
        case .lockAcquisitionFailed(let id, let err):
            return "LOCK_ACQUISITION_FAILED: Failed to acquire POSIX lock for ticket '\(id)' (errno: \(err))."
        case .storagePermissionDenied(let p, let r):
            return "STORAGE_PERMISSION_DENIED: Access denied to path '\(p)': \(r)."
        case .storageDirectoryOwnershipMismatch(let p, let expUid, let actUid):
            return "STORAGE_OWNERSHIP_MISMATCH: Base directory '\(p)' owner UID \(actUid) does not match process UID \(expUid)."
        case .serializationError(let id, let r):
            return "SERIALIZATION_ERROR: Failed to serialize/deserialize ticket '\(id)': \(r)."
        case .targetVerificationFailed(let id, let r, let s):
            return "TARGET_VERIFICATION_FAILED: Target element verification failed for ticket '\(id)' (status: \(s)): \(r)."
        }
    }
}

// MARK: - ApprovalStore Protocol

public protocol ApprovalStoreProtocol: Sendable {
    func createTicket(
        action: String,
        locator: ElementLocator,
        arguments: [String: String],
        metadata: [String: String],
        sessionId: String,
        callerId: String?,
        spaceId: String?
    ) throws -> ApprovalTicket

    func getTicket(ticketId: String) throws -> ApprovalTicket?
    func approveTicket(ticketId: String, approvedBy: String?) throws -> ApprovalTicket
    func rejectTicket(ticketId: String, rejectedBy: String?, reason: String?) throws -> ApprovalTicket
    func consumeTicket(ticketId: String) throws -> ApprovalTicket
    func invalidateTicket(ticketId: String, reason: String) throws -> ApprovalTicket
    func listTickets(status: TicketStatus?) throws -> [ApprovalTicket]
    func purgeExpiredTickets() throws -> Int
}

extension ApprovalStoreProtocol {
    public func createTicket(
        action: String,
        locator: ElementLocator,
        arguments: [String: String] = [:],
        metadata: [String: String] = [:]
    ) throws -> ApprovalTicket {
        try createTicket(
            action: action,
            locator: locator,
            arguments: arguments,
            metadata: metadata,
            sessionId: "default",
            callerId: nil,
            spaceId: nil
        )
    }

    public func createTicket(
        action: String,
        locator: ElementLocator,
        arguments: [String: String] = [:],
        metadata: [String: String] = [:],
        sessionId: String = "default"
    ) throws -> ApprovalTicket {
        try createTicket(
            action: action,
            locator: locator,
            arguments: arguments,
            metadata: metadata,
            sessionId: sessionId,
            callerId: nil,
            spaceId: nil
        )
    }

    public func approveTicket(ticketId: String, approvedBy: String? = nil) throws -> ApprovalTicket {
        try approveTicket(ticketId: ticketId, approvedBy: approvedBy)
    }

    public func rejectTicket(ticketId: String, rejectedBy: String? = nil, reason: String? = nil) throws -> ApprovalTicket {
        try rejectTicket(ticketId: ticketId, rejectedBy: rejectedBy, reason: reason)
    }

    public func listTickets(status: TicketStatus? = nil) throws -> [ApprovalTicket] {
        try listTickets(status: status)
    }
}
