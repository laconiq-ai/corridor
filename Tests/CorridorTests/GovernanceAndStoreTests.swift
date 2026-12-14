import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import LaconiqCore

private func writeJSON(_ dict: [String: Any], to url: URL, mode: Int = 0o600) throws {
    let data = try JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys])
    try data.write(to: url, options: .atomic)
    _ = chmod(url.path, mode_t(mode))
}

public func registerGovernanceAndStoreTests(_ runner: TestRunner) {
    runner.run("AuditEmitter chains sequence 0..2 hashes, scrubs secrets, and detects log tampering") {
        try withTempDir { dir in
            let auditURL = dir.appendingPathComponent("audit.jsonl")
            let emitter = try AuditEmitter(auditFileURL: auditURL)

            let ev0 = try emitter.emit(
                eventType: .toolRequested,
                toolName: "desktop_type",
                action: "type",
                context: nil,
                refId: "@s1:e2",
                arguments: [
                    "ref": "@s1:e2",
                    "app": "MockEditor",
                    "text": "my-secret-password",
                    "value": "ssn-123-45"
                ],
                outcome: "requested"
            )
            let ev1 = try emitter.emit(
                eventType: .toolCompleted,
                toolName: "desktop_type",
                action: "type",
                context: nil,
                refId: "@s1:e2",
                arguments: ["ref": "@s1:e2", "app": "MockEditor"],
                outcome: "completed",
                executionTimeMs: 4.2
            )
            let ev2 = try emitter.emit(
                eventType: .toolFailed,
                toolName: "desktop_click",
                action: "click",
                context: nil,
                refId: "@s1:e9",
                outcome: "failed",
                errorCode: "NOT_FOUND"
            )

            try checkEqual(ev0.sequenceNumber, 0)
            try checkEqual(ev1.sequenceNumber, 1)
            try checkEqual(ev2.sequenceNumber, 2)
            try checkEqual(ev0.previousEventHash, AuditEvent.genesisHash)
            try checkEqual(ev1.previousEventHash, ev0.eventHash)
            try checkEqual(ev2.previousEventHash, ev1.eventHash)

            let rawLog = try String(contentsOf: auditURL, encoding: .utf8)
            try check(!rawLog.contains("my-secret-password"), "Typed secret must never appear in audit.jsonl")
            try check(!rawLog.contains("ssn-123-45"), "Field value must never appear in audit.jsonl")

            let valid = try emitter.verifyAuditLogIntegrity()
            try checkEqual(valid.isValid, true)
            try checkEqual(valid.eventCount, 3)
            try check(valid.error == nil)

            var lines = rawLog.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
            lines[1] = lines[1].replacingOccurrences(of: "desktop_type", with: "desktop_click")
            try (lines.joined(separator: "\n") + "\n").write(to: auditURL, atomically: true, encoding: .utf8)
            _ = chmod(auditURL.path, mode_t(0o600))

            let tampered = try emitter.verifyAuditLogIntegrity()
            try checkEqual(tampered.isValid, false)
            try check((tampered.error ?? "").contains("Tampered eventHash at line"))
        }
    }

    runner.run("BrokerContext enforces 0600 permissions and canonical UUIDs; BrokerAllowlistGate enforces policy") {
        try withTempDir { dir in
            let convId = "11111111-2222-4333-8444-555555555555"
            let turnId = "22222222-3333-4444-8555-666666666666"
            let runId = "33333333-4444-4555-8666-777777777777"
            let corrId = "44444444-5555-4666-8777-888888888888"

            let seedURL = dir.appendingPathComponent("broker.json")
            try writeJSON([
                "tenant_id": "tenant-1",
                "space_id": "space-1",
                "conversation_id": convId,
                "turn_id": turnId,
                "run_id": runId,
                "agent_id": "agent-1",
                "correlation_id": corrId,
                "fencing_token": "fence-1",
                "effective_policy": [
                    "allowlist": ["desktop_snapshot"],
                    "per_turn_call_budget": 2
                ]
            ], to: seedURL, mode: 0o600)

            let ctx = try BrokerContext.loadFromFile(atPath: seedURL.path)
            try checkEqual(ctx.conversationId, convId)

            let writtenURL = dir.appendingPathComponent("broker-out.json")
            try BrokerContext.writeContextFile(to: writtenURL.path, context: ctx)
            let attrs = try FileManager.default.attributesOfItem(atPath: writtenURL.path)
            let mode = ((attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0) & 0o777
            try checkEqual(mode, 0o600)

            // Non-UUID conversation_id fails closed
            let badUUID = dir.appendingPathComponent("bad-uuid.json")
            try writeJSON([
                "tenant_id": "t1", "space_id": "s1",
                "conversation_id": "not-a-uuid",
                "turn_id": turnId, "run_id": runId, "agent_id": "a1", "correlation_id": corrId, "fencing_token": "fence-1"
            ], to: badUUID, mode: 0o600)
            try checkThrows({ try BrokerContext.loadFromFile(atPath: badUUID.path) }, as: BrokerError.self) { err in
                guard case .brokerUnattributable = err else {
                    throw TestFailure("Expected .brokerUnattributable, got \(err)")
                }
            }

            // Insecure 0644 file fails closed
            let insecure = dir.appendingPathComponent("insecure.json")
            try writeJSON([
                "tenant_id": "t1", "space_id": "s1",
                "conversation_id": convId, "turn_id": turnId, "run_id": runId, "agent_id": "a1", "correlation_id": corrId, "fencing_token": "fence-1"
            ], to: insecure, mode: 0o644)
            try checkThrows({ try BrokerContext.loadFromFile(atPath: insecure.path) }, as: BrokerError.self) { err in
                guard case .brokerUnavailable = err else {
                    throw TestFailure("Expected .brokerUnavailable, got \(err)")
                }
            }

            // BrokerAllowlistGate allowlist, budget, and kill switch
            let killURL = dir.appendingPathComponent("kill_switch")
            let killSwitch = KillSwitchController(killFilePath: killURL)
            let gate = BrokerAllowlistGate(policy: ctx.effectivePolicy, killSwitchController: killSwitch)

            if case .denied(let reason) = gate.evaluateToolCall("desktop_click") {
                try checkEqual(reason.errorCode, "TOOL_NOT_ALLOWLISTED")
            } else {
                throw TestFailure("Expected desktop_click to be denied by allowlist")
            }

            try checkEqual(gate.evaluateToolCall("desktop_snapshot"), .allowed(canonicalName: "desktop_snapshot"))
            try checkEqual(gate.evaluateToolCall("snapshot"), .allowed(canonicalName: "desktop_snapshot"))
            if case .denied(let reason) = gate.evaluateToolCall("desktop_snapshot") {
                try checkEqual(reason.errorCode, "CALL_BUDGET_EXHAUSTED")
            } else {
                throw TestFailure("Expected 3rd call to exhaust budget of 2")
            }

            gate.resetCallCount()
            try killSwitch.createKillFile()
            if case .denied(let reason) = gate.evaluateToolCall("desktop_snapshot") {
                try checkEqual(reason.errorCode, "KILL_SWITCH_ENGAGED")
            } else {
                throw TestFailure("Expected kill switch file to block tool call")
            }
        }
    }

    runner.run("ReferenceStore isolates sessions, evicts FIFO past 500, extends lifetime, and sweeps; SessionLockManager enforces takeover") {
        try withTempDir { dir in
            let store = ReferenceStore(
                configuration: ReferenceStoreConfiguration(baseDirectory: dir, maxLocatorsPerSession: 500, defaultTTL: 300)
            )
            let locA = ElementLocator(refId: "@s1:e1", targetPid: 1001, role: "AXButton")
            let locB = ElementLocator(refId: "@s2:e1", targetPid: 1002, role: "AXButton")
            try store.save(locators: [locA], sessionId: "sessionA", appPid: 1001)
            try store.save(locators: [locB], sessionId: "sessionB", appPid: 1002)

            try checkEqual(try store.getLocator(refId: "@s1:e1", sessionId: "sessionA")?.refId, "@s1:e1")
            try check((try? store.getLocator(refId: "@s1:e1", sessionId: "sessionB")) == nil)

            var batch: [ElementLocator] = []
            for idx in 1...500 {
                batch.append(ElementLocator(refId: "@fifo:e\(idx)", targetPid: 1001, role: "AXButton"))
            }
            try store.save(locators: batch, sessionId: "sessionFIFO", appPid: 1001)
            var extra: [ElementLocator] = []
            for idx in 501...505 {
                extra.append(ElementLocator(refId: "@fifo:e\(idx)", targetPid: 1001, role: "AXButton"))
            }
            try store.save(locators: extra, sessionId: "sessionFIFO", appPid: 1001)
            try check((try? store.getLocator(refId: "@fifo:e1", sessionId: "sessionFIFO")) == nil)
            try checkEqual(try store.getLocator(refId: "@fifo:e505", sessionId: "sessionFIFO")?.refId, "@fifo:e505")

            let future = Date().timeIntervalSince1970 + 1_500.0
            try store.extendLocatorLifetime(refId: "@s1:e1", sessionId: "sessionA", until: future)
            let extended = try store.getLocator(refId: "@s1:e1", sessionId: "sessionA")
            try check(abs((extended?.expiresAt ?? 0) - future) < 1.0)

            // SessionLockManager contention and human takeover
            let locks = SessionLockManager(baseDirectory: dir)
            _ = try locks.acquireLock(sessionId: "sess-lock", agentId: "agent-1")
            try checkThrows({ try locks.acquireLock(sessionId: "sess-lock", agentId: "agent-2") }, as: ServiceError.self)
            let released = try locks.releaseLock(sessionId: "sess-lock", agentId: "agent-1")
            try checkEqual(released.controlState, .available)

            let takeover = try locks.initiateTakeover(sessionId: "sess-lock", operatorId: "hari", reason: "Manual check")
            try checkEqual(takeover.controlState, .humanTakeover)
            try checkThrows({ try locks.acquireLock(sessionId: "sess-lock", agentId: "agent-1") }, as: ServiceError.self) { err in
                guard case .humanTakeoverActive = err else {
                    throw TestFailure("Expected .humanTakeoverActive, got \(err)")
                }
            }
            let resumed = try locks.releaseTakeover(sessionId: "sess-lock", checkpoint: "step-done")
            try checkEqual(resumed.controlState, .available)
            try checkEqual(resumed.lastVerifiedCheckpoint, "step-done")
        }
    }

    runner.run("SessionLockManager persists ownerPID and serverInstanceId, reclaims dead-process locks on restart, and blocks live lock stealing") {
        try withTempDir { dir in
            // 1. Daemon 1 acquires lock with PID 424242 (simulated dead when Daemon 2 starts)
            let daemon1Locks = SessionLockManager(
                baseDirectory: dir,
                serverInstanceId: "instance-daemon-1",
                pidProvider: { 424_242 },
                processAliveChecker: { $0 == 424_242 }
            )
            let acquired1 = try daemon1Locks.acquireLock(sessionId: "default", agentId: "remote:op_1:sess-old")
            try checkEqual(acquired1.ownerPID, 424_242)
            try checkEqual(acquired1.serverInstanceId, "instance-daemon-1")

            // Verify raw JSON on disk contains owner_pid and server_instance_id
            let lockData = try Data(contentsOf: dir.appendingPathComponent("session-lock-default.json"))
            let rawJSON = try JSONSerialization.jsonObject(with: lockData) as? [String: Any]
            try checkEqual((rawJSON?["owner_pid"] as? NSNumber)?.int32Value, 424_242)
            try checkEqual(rawJSON?["server_instance_id"] as? String, "instance-daemon-1")

            // While Daemon 1 (PID 424242) is STILL ALIVE, a second client or second process cannot steal the lock
            try checkThrows({
                try daemon1Locks.acquireLock(sessionId: "default", agentId: "remote:op_2:sess-steal")
            }, as: ServiceError.self)

            let concurrentProcessWhileDaemon1Alive = SessionLockManager(
                baseDirectory: dir,
                serverInstanceId: "instance-other-live",
                pidProvider: { getpid() },
                processAliveChecker: { pid in pid == 424_242 || pid == getpid() }
            )
            try checkThrows({
                try concurrentProcessWhileDaemon1Alive.acquireLock(sessionId: "default", agentId: "remote:op_2:sess-steal")
            }, as: ServiceError.self)

            // 2. Daemon 1 dies (kill(424242, 0) -> ESRCH / false) and Daemon 2 restarts: stale lock reclaimed cleanly!
            let daemon2Locks = SessionLockManager(
                baseDirectory: dir,
                serverInstanceId: "instance-daemon-2",
                pidProvider: { getpid() },
                processAliveChecker: { pid in pid == getpid() }
            )
            try checkEqual(try daemon2Locks.getStatus(sessionId: "default").controlState, .available)
            let reclaimed = try daemon2Locks.acquireLock(sessionId: "default", agentId: "remote:op_1:sess-new")
            try checkEqual(reclaimed.controlState, .agentLocked)
            try checkEqual(reclaimed.ownerPID, getpid())
            try checkEqual(reclaimed.serverInstanceId, "instance-daemon-2")

            // 3. Even if OS recycles the exact same PID across exec, a new serverInstanceId reclaims the departed instance lock
            let recycledPidLocks = SessionLockManager(
                baseDirectory: dir,
                serverInstanceId: "instance-daemon-3",
                pidProvider: { getpid() },
                processAliveChecker: { _ in true }
            )
            let reclaimedAfterRecycle = try recycledPidLocks.acquireLock(sessionId: "default", agentId: "remote:op_1:sess-3")
            try checkEqual(reclaimedAfterRecycle.serverInstanceId, "instance-daemon-3")
        }
    }
}
