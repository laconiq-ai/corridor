import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import LaconiqCore

private func makeSampleLocator(
    refId: String = "@s1:e2",
    targetPid: Int32 = 1001,
    bundleId: String? = "com.laconiq.mock.editor",
    windowId: String? = "win_1",
    pathIndices: [Int] = [0, 0],
    role: String = "AXButton",
    subrole: String? = nil,
    identifier: String? = "btn_save",
    titleHash: String? = "000000007c954da4",
    expiresAt: Double = Date().timeIntervalSince1970 + 900.0
) -> ElementLocator {
    ElementLocator(
        refId: refId,
        targetPid: targetPid,
        bundleId: bundleId,
        processStartTime: 1_730_000_000.0,
        windowId: windowId,
        pathIndices: pathIndices,
        role: role,
        subrole: subrole,
        identifier: identifier,
        titleHash: titleHash,
        expiresAt: expiresAt
    )
}

private func posixPermissions(at url: URL) throws -> Int {
    let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
    guard let raw = attrs[.posixPermissions] as? NSNumber else {
        throw TestFailure("Missing POSIX permissions on \(url.lastPathComponent)")
    }
    return raw.intValue & 0o777
}

public func registerApprovalAndDigestTests(_ runner: TestRunner) {
    runner.run("DigestEngine.sha256 matches RFC 6234 empty, short, boundary, and multi-block vectors") {
        try checkEqual(
            DigestEngine.sha256(""),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        )
        try checkEqual(
            DigestEngine.sha256("abc"),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
        let boundary56 = "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"
        try checkEqual(
            DigestEngine.sha256(boundary56),
            "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"
        )
        let exact64 = String(repeating: "a", count: 64)
        try checkEqual(
            DigestEngine.sha256(exact64),
            "ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb"
        )
        let multiBlock112 =
            "abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu"
        let digest = DigestEngine.sha256(multiBlock112)
        try checkEqual(digest, "cf5b16a778af8380036ce59e7b0492370b249b11e8f07a51afac45037afee9d1")
        try checkEqual(digest.count, 64)
    }

    runner.run("ElementLocator.canonicalTargetString joins 7 fields and withExpiresAt preserves target digest") {
        let baseExpiry = 1_750_000_000.0
        let locator = makeSampleLocator(role: "AXButton", expiresAt: baseExpiry)
        let canonical = locator.canonicalTargetString
        let parts = canonical.split(separator: "|", omittingEmptySubsequences: false)
        try checkEqual(parts.count, 7)
        let baseDigest = ApprovalTicket.computeTargetDigest(locator: locator)
        try checkEqual(baseDigest, DigestEngine.sha256(canonical))

        let extended = locator.withExpiresAt(baseExpiry + 1_800.0)
        try checkEqual(extended.expiresAt, baseExpiry + 1_800.0)
        try checkEqual(ApprovalTicket.computeTargetDigest(locator: extended), baseDigest)

        let mutatedRole = makeSampleLocator(role: "AXTextField", expiresAt: baseExpiry)
        try check(ApprovalTicket.computeTargetDigest(locator: mutatedRole) != baseDigest)
    }

    runner.run("ApprovalTicket.computeArgumentsDigest handles empty map and sorts keys deterministically") {
        try checkEqual(ApprovalTicket.computeArgumentsDigest([:]), "")
        let orderA = ["zebra": "3", "alpha": "1", "middle": "2"]
        let orderB = ["middle": "2", "alpha": "1", "zebra": "3"]
        let digestA = ApprovalTicket.computeArgumentsDigest(orderA)
        let digestB = ApprovalTicket.computeArgumentsDigest(orderB)
        try checkEqual(digestA.count, 64)
        try checkEqual(digestA, digestB)
        try check(ApprovalTicket.computeArgumentsDigest(["alpha": "9", "middle": "2", "zebra": "3"]) != digestA)
    }

    runner.run("ApprovalStore creates 0600 pending ticket, blocks unapproved consume, and enforces single-use replay lock") {
        try withTempDir { dir in
            let store = try ApprovalStore(baseDirectory: dir, defaultTTL: 600)
            let locator = makeSampleLocator()
            let created = try store.createTicket(
                action: "click",
                locator: locator,
                arguments: ["refId": "@s1:e2", "headed": "false"],
                sessionId: "sess-a"
            )
            try checkEqual(created.status, .pending)
            try check(abs((created.expiresAt - created.createdAt) - 600.0) < 2.0)

            let ticketFile = dir.appendingPathComponent("ticket-\(created.ticketId).json")
            try checkEqual(try posixPermissions(at: ticketFile), 0o600)

            try checkThrows({ try store.consumeTicket(ticketId: created.ticketId) }, as: ApprovalError.self) { err in
                guard case .ticketNotApproved = err else {
                    throw TestFailure("Expected .ticketNotApproved, got \(err)")
                }
            }

            let approved = try store.approveTicket(ticketId: created.ticketId, approvedBy: "operator_1")
            try checkEqual(approved.status, .approved)
            try checkEqual(approved.approvedBy, "operator_1")

            try checkThrows({ try store.approveTicket(ticketId: created.ticketId, approvedBy: "op2") }, as: ApprovalError.self) { err in
                guard case .invalidStatusTransition = err else {
                    throw TestFailure("Expected .invalidStatusTransition, got \(err)")
                }
            }

            let consumed = try store.consumeTicket(ticketId: created.ticketId)
            try checkEqual(consumed.status, .consumed)

            try checkThrows({ try store.consumeTicket(ticketId: created.ticketId) }, as: ApprovalError.self) { err in
                guard case .ticketAlreadyConsumed = err else {
                    throw TestFailure("Expected .ticketAlreadyConsumed on replay, got \(err)")
                }
            }
        }
    }

    runner.run("ApprovalStore handles rejection, zero-TTL expiry, tamper invalidation, traversal IDs, and purge") {
        try withTempDir { dir in
            let store = try ApprovalStore(baseDirectory: dir)
            let tReject = try store.createTicket(action: "focus", locator: makeSampleLocator(), arguments: ["refId": "@s1:e2"])
            let rejected = try store.rejectTicket(ticketId: tReject.ticketId, rejectedBy: "op", reason: "Wrong button")
            try checkEqual(rejected.status, .rejected)
            try checkEqual(rejected.rejectionReason, "Wrong button")
            try checkThrows({ try store.consumeTicket(ticketId: tReject.ticketId) }, as: ApprovalError.self) { err in
                guard case .ticketRejected = err else {
                    throw TestFailure("Expected .ticketRejected, got \(err)")
                }
            }

            // Zero-TTL expiry
            let zeroStore = try ApprovalStore(baseDirectory: dir, defaultTTL: 0)
            let expTicket = try zeroStore.createTicket(action: "click", locator: makeSampleLocator())
            usleep(5_000)
            try checkEqual(try zeroStore.getTicket(ticketId: expTicket.ticketId)?.status, .expired)
            try checkThrows({ try zeroStore.approveTicket(ticketId: expTicket.ticketId) }, as: ApprovalError.self) { err in
                guard case .ticketExpired = err else {
                    throw TestFailure("Expected .ticketExpired, got \(err)")
                }
            }

            // On-disk locator tamper detection
            let tamperTicket = try store.createTicket(action: "click", locator: makeSampleLocator())
            _ = try store.approveTicket(ticketId: tamperTicket.ticketId)
            let fileURL = dir.appendingPathComponent("ticket-\(tamperTicket.ticketId).json")
            guard var rootJSON = try JSONSerialization.jsonObject(with: Data(contentsOf: fileURL)) as? [String: Any],
                  var locJSON = rootJSON["locator"] as? [String: Any] else {
                throw TestFailure("Missing locator object in ticket JSON")
            }
            locJSON["role"] = "AXSecureTextField"
            rootJSON["locator"] = locJSON
            try JSONSerialization.data(withJSONObject: rootJSON, options: [.sortedKeys]).write(to: fileURL, options: .atomic)
            _ = chmod(fileURL.path, mode_t(0o600))

            try checkThrows({ try store.consumeTicket(ticketId: tamperTicket.ticketId) }, as: ApprovalError.self) { err in
                guard case .tamperedTargetDigest = err else {
                    throw TestFailure("Expected .tamperedTargetDigest, got \(err)")
                }
            }
            try checkEqual(try store.getTicket(ticketId: tamperTicket.ticketId)?.status, .invalidated)

            // Invalid / traversal ticket IDs
            for badId in ["../evil", "", String(repeating: "x", count: 65)] {
                try checkThrows({ try store.getTicket(ticketId: badId) as Any }, as: ApprovalError.self)
            }

            // Purge expired tickets while keeping active ones
            let activeTicket = try store.createTicket(action: "click", locator: makeSampleLocator())
            let purgedCount = try store.purgeExpiredTickets()
            try check(purgedCount >= 1)
            try check(try store.getTicket(ticketId: expTicket.ticketId) == nil)
            try checkEqual(try store.getTicket(ticketId: activeTicket.ticketId)?.ticketId, activeTicket.ticketId)
        }
    }
}
