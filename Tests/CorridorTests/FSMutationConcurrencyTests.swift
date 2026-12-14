import Foundation
import LaconiqCore
import LaconiqCommander

public func registerFSMutationConcurrencyTests(_ runner: TestRunner) {
    runner.run("FSMutationService enforces two-turn ticketed writes, auto-approve secret blocks, and expected_sha256 edit concurrency") {
        try withTempDir { dir in
            let root = dir.appendingPathComponent("ws", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let approvalStore = try ApprovalStore(baseDirectory: dir.appendingPathComponent("approvals"))
            let jail = try PathJail(allowRoots: [root.path])
            let mutator = FSMutationService(jail: jail, approvalStore: approvalStore, autoApproveScopedWrites: false)
            let reader = FSReadAndSearchService(jail: jail)

            // 1. Two-turn fs_write
            let payload = Data("hello world\n".utf8)
            guard case .approvalRequired(let ticket) = try mutator.writeFile(path: "notes.txt", content: payload) else {
                throw TestFailure("Expected approvalRequired on fs_write")
            }
            _ = try approvalStore.approveTicket(ticketId: ticket.ticketId, approvedBy: "test_operator")

            // Tampered content rejected without burning ticket
            try checkThrows({
                try mutator.writeFile(path: "notes.txt", content: Data("different\n".utf8), approvalTicketId: ticket.ticketId)
            }, as: ServiceError.self) { err in
                try checkEqual(err.code, "TAMPERED_ARGUMENTS_DIGEST")
            }

            // Original bound content succeeds
            guard case .executed(let writeSummary) = try mutator.writeFile(
                path: "notes.txt", content: payload, approvalTicketId: ticket.ticketId
            ) else {
                throw TestFailure("Expected executed write")
            }
            try check(writeSummary.created)

            // 2. Optimistic-concurrency fs_edit: stale SHA fails closed with ERR_FS_SHA256_MISMATCH
            let readBefore = try reader.readFile(path: "notes.txt")
            try checkThrows({
                try mutator.editFile(
                    path: "notes.txt",
                    oldText: "world",
                    newText: "LaconIQ",
                    expectedSha256: String(repeating: "0", count: 64)
                )
            }, as: CommanderError.self) { err in
                try checkEqual(err.code, .fsSha256Mismatch)
            }

            // Matching SHA issues ticket -> approve -> executes atomic swap
            guard case .approvalRequired(let editTicket) = try mutator.editFile(
                path: "notes.txt",
                oldText: "world",
                newText: "LaconIQ",
                expectedSha256: readBefore.sha256
            ) else {
                throw TestFailure("Expected approvalRequired on fs_edit")
            }
            _ = try approvalStore.approveTicket(ticketId: editTicket.ticketId, approvedBy: "test_operator")
            guard case .executed(let editSummary) = try mutator.editFile(
                path: "notes.txt",
                oldText: "world",
                newText: "LaconIQ",
                expectedSha256: readBefore.sha256,
                approvalTicketId: editTicket.ticketId
            ) else {
                throw TestFailure("Expected executed fs_edit")
            }
            try checkEqual(editSummary.replacements, 1)
            try checkEqual(try reader.readFile(path: "notes.txt").content, "hello LaconIQ\n")

            // 3. autoApproveScopedWrites skips ticket for safe files, STILL blocks .env
            let autoMutator = FSMutationService(jail: jail, approvalStore: approvalStore, autoApproveScopedWrites: true)
            guard case .executed = try autoMutator.writeFile(path: "fast.txt", content: Data("ok".utf8)) else {
                throw TestFailure("Expected immediate execution under autoApproveScopedWrites")
            }
            try checkThrows({
                try autoMutator.writeFile(path: ".env", content: Data("A=B".utf8))
            }, as: CommanderError.self) { err in
                try checkEqual(err.code, .fsSecretDenylist)
            }

            // 4. Large (>128 KiB) fs_write + atomic append + fs_stat SHA-256 verification
            try FileManager.default.createDirectory(at: root.appendingPathComponent("design", isDirectory: true), withIntermediateDirectories: true)
            let chunkA = Data(repeating: 0x41, count: 140_000)
            let chunkB = Data(repeating: 0x42, count: 160_000)
            guard case .executed(let wA) = try autoMutator.writeFile(path: "design/DESIGN.md", content: chunkA, append: false) else {
                throw TestFailure("Expected executed large initial fs_write")
            }
            try check(wA.created)
            try checkEqual(wA.byteCount, 140_000)
            guard case .executed(let wB) = try autoMutator.writeFile(path: "design/DESIGN.md", content: chunkB, append: true) else {
                throw TestFailure("Expected executed large append fs_write")
            }
            try check(!wB.created)
            try checkEqual(wB.byteCount, 300_000)
            let st = try reader.statPath(path: "design/DESIGN.md")
            try checkEqual(st.sizeBytes, UInt64(300_000))
            try checkEqual(st.sha256, wB.sha256)
        }
    }
}
