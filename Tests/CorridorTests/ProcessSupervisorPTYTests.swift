import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import LaconiqCore
import LaconiqCommander

public func registerProcessSupervisorPTYTests(_ runner: TestRunner) {
    runner.run("PTYRingBuffer tracks 1 MiB overflow and ProcessSupervisor enforces tickets, env scrubbing, PTY output, concurrency cap, and pgid reaping") {
        let ring = PTYRingBuffer(capacity: 16)
        ring.append(Data("0123456789".utf8))
        ring.append(Data("abcdefghij".utf8))
        let slice = ring.read(fromOffset: 0)
        try checkEqual(slice.droppedBytes, 4)
        try checkEqual(slice.startOffset, 4)
        try checkEqual(slice.nextOffset, 20)
        try checkEqual(String(decoding: slice.data, as: UTF8.self), "456789abcdefghij")

        try withTempDir { dir in
            let root = dir.appendingPathComponent("ws", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let jail = try PathJail(allowRoots: [root.path])
            let approvalStore = try ApprovalStore(baseDirectory: dir.appendingPathComponent("approvals"))
            let supervisor = ProcessSupervisor(jail: jail, approvalStore: approvalStore, maxConcurrent: 2)

            // 1. Two-turn PTY execution proving env scrubbing and output capture
            let args = ["-c", "printf 'OUT:%s' \"${OPENAI_API_KEY:-SCRUBBED}\""]
            guard case .approvalRequired(let t1) = try supervisor.startProcess(
                executable: "/bin/sh",
                arguments: args,
                extraEnv: ["OPENAI_API_KEY": "must-not-leak"],
                usePTY: true,
                sessionId: "s1"
            ) else {
                throw TestFailure("Expected approvalRequired for /bin/sh")
            }
            _ = try approvalStore.approveTicket(ticketId: t1.ticketId, approvedBy: "tester")
            guard case .executed(let started) = try supervisor.startProcess(
                executable: "/bin/sh",
                arguments: args,
                extraEnv: ["OPENAI_API_KEY": "must-not-leak"],
                usePTY: true,
                sessionId: "s1",
                approvalTicketId: t1.ticketId
            ) else {
                throw TestFailure("Expected process start after ticket approval")
            }

            var finalSnap = started
            let waitUntil = Date().addingTimeInterval(3.0)
            while finalSnap.isRunning && Date() < waitUntil {
                usleep(25_000)
                finalSnap = try supervisor.getStatus(procSessionId: started.procSessionId, sessionId: "s1")
            }
            try check(!finalSnap.isRunning)
            try check(finalSnap.outputText.contains("OUT:SCRUBBED"))
            try check(!finalSnap.outputText.contains("must-not-leak"))

            // 2. Concurrency cap (maxConcurrent == 2) & disconnect pgid reaping
            let allowGate = CommandPolicyGate(allowlistRules: [
                SignedCommandAllowlistRule(executableRealPath: "/bin/sleep", allowedArgPrefixes: [["10"]])
            ])
            let cappedSup = ProcessSupervisor(jail: jail, policyGate: allowGate, approvalStore: approvalStore, maxConcurrent: 2)
            guard case .executed(let p1) = try cappedSup.startProcess(executable: "/bin/sleep", arguments: ["10"], sessionId: "remote-s") else {
                throw TestFailure("Expected sleep 1")
            }
            guard case .executed = try cappedSup.startProcess(executable: "/bin/sleep", arguments: ["10"], sessionId: "remote-s") else {
                throw TestFailure("Expected sleep 2")
            }
            try checkThrows({
                try cappedSup.startProcess(executable: "/bin/sleep", arguments: ["10"], sessionId: "remote-s")
            }, as: CommanderError.self) { err in
                try checkEqual(err.code, .procLimitExceeded)
            }

            // Disconnect cleanup immediately reaps all processes in session "remote-s"
            cappedSup.terminateAllForSession(sessionId: "remote-s")
            let reapedStatus = try cappedSup.getStatus(procSessionId: p1.procSessionId, sessionId: "remote-s")
            try check(!reapedStatus.isRunning)
        }
    }
}
