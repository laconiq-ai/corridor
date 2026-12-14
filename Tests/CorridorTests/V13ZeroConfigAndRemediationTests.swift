import Foundation
#if canImport(Darwin)
import Darwin
#endif
import LaconiqCore
import LaconiqCommander
import LaconiqMock
#if os(macOS)
import LaconiqMacOS
#endif

public func registerV13ZeroConfigAndRemediationTests(_ runner: TestRunner) {
    runner.run("v1.3 E2E Defect 2: PathJail expands leading tilde ~/ under HOME while still rejecting bare ~ and $HOME") {
        try withTempDir { dir in
            let fakeHome = dir.appendingPathComponent("fakehome", isDirectory: true)
            let proj = fakeHome.appendingPathComponent("Projects/my-app", isDirectory: true)
            try FileManager.default.createDirectory(at: proj, withIntermediateDirectories: true)
            let sampleFile = proj.appendingPathComponent("README.md")
            try Data("hello v1.3\n".utf8).write(to: sampleFile)

            let priorHome = ProcessInfo.processInfo.environment["HOME"]
            setenv("HOME", fakeHome.path, 1)
            defer {
                if let priorHome { setenv("HOME", priorHome, 1) } else { unsetenv("HOME") }
            }

            let jail = try PathJail(allowRoots: ["~/Projects/my-app"])
            let resolved = try jail.resolveExisting("~/Projects/my-app/README.md")
            try check(resolved.realPath.hasSuffix("/Projects/my-app/README.md"), "Tilde path inside jail must resolve cleanly")

            var rejectedBareTilde = false
            do {
                _ = try PathJail(allowRoots: ["~"])
            } catch let err as CommanderError {
                rejectedBareTilde = (err.code == .invalidAllowRoot)
            }
            try check(rejectedBareTilde, "Bare '~' home root must still be rejected with ERR_INVALID_ALLOW_ROOT")
        }
    }

    runner.run("v1.3 E2E Defect 5: HandoverConsentStore defaults to CorridorIdentity.storageDirectoryURL() under custom TMPDIR") {
        try withTempDir { dir in
            let customTmp = dir.appendingPathComponent("custom-tmp", isDirectory: true)
            try FileManager.default.createDirectory(at: customTmp, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            _ = chmod(customTmp.path, mode_t(0o700))

            let priorTmp = ProcessInfo.processInfo.environment["TMPDIR"]
            setenv("TMPDIR", customTmp.path, 1)
            defer {
                if let priorTmp { setenv("TMPDIR", priorTmp, 1) } else { unsetenv("TMPDIR") }
            }

            let store = HandoverConsentStore()
            let expectedBase = CorridorIdentity.storageDirectoryURL().standardizedFileURL.path
            try checkEqual(store.baseDirectory.standardizedFileURL.path, expectedBase)
            let granted = try store.grant(sessionId: "s-e2e", allowedApp: "TextEdit", allowedWindowId: nil, ttl: 120, grantedBy: "op")
            try check(granted.isActive, "Grant written via default HandoverConsentStore under custom TMPDIR must be active")
            try checkEqual(HandoverConsentStore().currentGrant(sessionId: "s-e2e")?.grantId, granted.grantId)
        }
    }

    #if os(macOS)
    runner.run("v1.3 E2E Defect 1: AppResolver.liveRunningApplications discovers current live PIDs without an active AppKit RunLoop") {
        let apps = AppResolver().listApplications()
        try check(!apps.isEmpty, "AppResolver().listApplications must return live applications in headless CLI/MCP process")
        for app in apps {
            try check(app.pid > 0, "Every listed application must have a positive PID")
        }
    }
    #endif

    runner.run("v1.3 Drawer A: PermissionGrantLedger enforces HMAC-SHA256, POSIX flock concurrency, and symlink canonicalization") {
        try withTempDir { dir in
            let cfgDir = dir.appendingPathComponent("corridor-cfg", isDirectory: true)
            let realWs = dir.appendingPathComponent("real-work/app", isDirectory: true)
            let symWs = dir.appendingPathComponent("sym-work")
            try FileManager.default.createDirectory(at: realWs, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(at: symWs, withDestinationURL: dir.appendingPathComponent("real-work"))

            let ledger = try PermissionGrantLedger(baseDirectory: cfgDir)
            let t0: Double = 1_765_000_000.0

            var rejectedPermanent = false
            do {
                _ = try ledger.issueGrant(scope: .workspaceRoot, target: realWs.path, ttlSeconds: 30 * 86_400, issuedBy: .humanCLI, now: t0)
            } catch let err as PermissionGrantError {
                rejectedPermanent = (err.code == .invalidGrantScope)
            }
            try check(rejectedPermanent, "Grants exceeding 7-day max TTL must be rejected")

            // Symlinked target (/tmp -> /private/tmp style) must canonicalize and match realPath writes
            let symAppPath = symWs.appendingPathComponent("app").path
            let gWrite = try ledger.issueGrant(scope: .scopedWrites, target: symAppPath, ttlSeconds: 3600, issuedBy: .humanDashboard, now: t0)
            let realTargetFile = realWs.resolvingSymlinksInPath().appendingPathComponent("src/main.swift").path
            try check(try ledger.hasActiveScopedWriteGrant(forTargetPath: realTargetFile, now: t0 + 60), "Symlinked scoped_writes grant must authorize canonical realPath")
            try check(!(try ledger.hasActiveScopedWriteGrant(forTargetPath: realTargetFile, now: t0 + 3601)), "Expired grant must not authorize writes")

            // 16-way concurrent multi-instance ledger writes must lose 0 grants and Emergency Revoke must revoke all cleanly
            let group = DispatchGroup()
            let errLock = NSLock()
            var concErrors: [String] = []
            for idx in 0..<16 {
                DispatchQueue.global().async(group: group) {
                    do {
                        let inst = try PermissionGrantLedger(baseDirectory: cfgDir)
                        _ = try inst.issueGrant(
                            scope: .commandPrefix, target: "pytest",
                            allowedArgPrefix: ["-k", "case_\(idx)"], ttlSeconds: 3600,
                            issuedBy: .humanCLI, now: t0 + 10
                        )
                    } catch {
                        errLock.lock(); concErrors.append(error.localizedDescription); errLock.unlock()
                    }
                }
            }
            group.wait()
            try check(concErrors.isEmpty, "Concurrent grant writes failed: \(concErrors)")
            let activeBeforeRevoke = try PermissionGrantLedger(baseDirectory: cfgDir).listAllGrants(includeInactive: false, now: t0 + 20)
            try checkEqual(activeBeforeRevoke.count, 17, "All 16 concurrent command grants + 1 write grant must survive without lost writes")

            let revokedCount = try PermissionGrantLedger(baseDirectory: cfgDir).revokeAll(now: t0 + 30)
            try checkEqual(revokedCount, 17)
            try checkEqual(try PermissionGrantLedger(baseDirectory: cfgDir).listAllGrants(includeInactive: false, now: t0 + 31).count, 0)

            var blockedMCPMutation = false
            do {
                try PermissionGrantLedger.assertNoMCPGrantMutation(toolName: "corridor_grant_create")
            } catch let err as PermissionGrantError {
                blockedMCPMutation = (err.code == .mcpMutationForbidden)
            }
            try check(blockedMCPMutation, "MCP grant mutation tool names must fail closed with ERR_GRANT_MCP_MUTATION_FORBIDDEN")

            let grantsFile = cfgDir.appendingPathComponent("grants.json")
            let rawText = try String(contentsOf: grantsFile, encoding: .utf8)
            let tampered = rawText.replacingOccurrences(of: String(Int(gWrite.expiresAt)), with: String(Int(gWrite.expiresAt + 99999)))
            try Data(tampered.utf8).write(to: grantsFile)
            _ = chmod(grantsFile.path, mode_t(0o600))

            var detectedTamper = false
            do {
                _ = try ledger.listAllGrants(now: t0 + 10)
            } catch let err as PermissionGrantError {
                detectedTamper = (err.code == .signatureInvalid)
            }
            try check(detectedTamper, "Tampered grants.json must fail closed with ERR_GRANT_SIGNATURE_INVALID")
        }
    }

    runner.run("v1.3 Drawer B: WorkspaceMemoryStore enforces POSIX flock concurrency, corrupt-store quarantine, KEY-1, & 31/34 tools") {
        try withTempDir { dir in
            let cfgDir = dir.appendingPathComponent("cfg", isDirectory: true)
            let ws = dir.appendingPathComponent("repo", isDirectory: true)
            try FileManager.default.createDirectory(at: ws, withIntermediateDirectories: true)

            let mem = try WorkspaceMemoryStore(baseDirectory: cfgDir)
            let group = DispatchGroup()
            for idx in 0..<16 {
                DispatchQueue.global().async(group: group) {
                    if let inst = try? WorkspaceMemoryStore(baseDirectory: cfgDir) {
                        _ = try? inst.upsert(workspaceScope: ws.path, key: "note_\(idx)", value: "val_\(idx)", updatedBy: "conc")
                    }
                }
            }
            group.wait()
            try checkEqual(try mem.listVerified(workspaceScope: ws.path).count, 16, "16 concurrent memory writes must preserve all 16 entries")

            for badKey in ["stripe_secret", "github_token", "db_password", "openai_api_key", "private_cert"] {
                var rejected = false
                do {
                    _ = try mem.upsert(workspaceScope: ws.path, key: badKey, value: "benign_text", updatedBy: "test")
                } catch let err as WorkspaceMemoryError {
                    rejected = (err.code == .secretRejected)
                }
                try check(rejected, "KEY-1 guard must reject credential key name '\(badKey)'")
            }

            let sampleFakeJwt = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.c2lnbmF0dXJlX3Rlc3RfMTIzNDU2"
            let badValues = [
                "-----BEGIN PRIVATE KEY----- synthetic_test_material",
                sampleFakeJwt,
                "postgres://admin:superpass123@db.internal:5432/prod",
                "lcq_sess_1234567890abcdef1234567890"
            ]
            for badVal in badValues {
                var rejected = false
                do {
                    _ = try mem.upsert(workspaceScope: ws.path, key: "build_note", value: badVal, updatedBy: "test")
                } catch let err as WorkspaceMemoryError {
                    rejected = (err.code == .secretRejected) && !err.localizedDescription.contains(badVal)
                }
                try check(rejected, "KEY-1 guard must reject secret-shaped value without echoing secret")
            }

            let approvals = try ApprovalStore(baseDirectory: dir.appendingPathComponent("approvals"))
            let packDefault = try CommanderMCPToolPack(
                config: CommanderProfileConfig(allowRoots: [ws.path], enableWorkspaceMemory: false),
                commanderDriver: MockCommanderDriver(),
                approvalStore: approvals
            )
            try checkEqual(packDefault.tools.count, 14)

            let packWithMem = try CommanderMCPToolPack(
                config: CommanderProfileConfig(allowRoots: [ws.path], enableWorkspaceMemory: true),
                commanderDriver: MockCommanderDriver(),
                approvalStore: approvals,
                memoryStore: mem
            )
            try checkEqual(packWithMem.tools.count, 17)

            // Corrupt workspace-memory.json must be preserved in .corrupt-*.bak and fail closed with ERR_MEMORY_CORRUPT_STORE
            let memFile = cfgDir.appendingPathComponent("workspace-memory.json")
            let corruptPayload = Data("{corrupt_recoverable_notes".utf8)
            try corruptPayload.write(to: memFile)
            _ = chmod(memFile.path, mode_t(0o600))

            var caughtCorrupt = false
            do {
                _ = try mem.upsert(workspaceScope: ws.path, key: "after_corrupt", value: "must_not_clobber", updatedBy: "test")
            } catch let err as WorkspaceMemoryError {
                caughtCorrupt = (err.code == .corruptStore)
            }
            try check(caughtCorrupt, "Upsert over malformed workspace-memory.json must fail closed with ERR_MEMORY_CORRUPT_STORE")
            try checkEqual(try Data(contentsOf: memFile), corruptPayload, "Original workspace-memory.json bytes must never be overwritten")
            let baks = try FileManager.default.contentsOfDirectory(atPath: cfgDir.path).filter { $0.hasPrefix("workspace-memory.corrupt-") }
            try check(!baks.isEmpty, "Corrupt snapshot backup file must be created")
        }
    }

    runner.run("v1.3 Round 4 CLI: corridor up opt-in memory, client detection, & permissions --prompt pass-through") {
        try withTempDir { dir in
            let binPath = URL(fileURLWithPath: CommandLine.arguments[0])
                .deletingLastPathComponent()
                .appendingPathComponent("laconiq-corridor")
                .path
            guard FileManager.default.isExecutableFile(atPath: binPath) else { return }

            let fakeHome = dir.appendingPathComponent("fakehome", isDirectory: true)
            let tmpDir = dir.appendingPathComponent("tmp", isDirectory: true)
            let cfgDir = dir.appendingPathComponent("cfg", isDirectory: true)
            let wsDir = fakeHome.appendingPathComponent("Projects/demo", isDirectory: true)
            try FileManager.default.createDirectory(at: wsDir, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            _ = chmod(tmpDir.path, mode_t(0o700))

            func runCLI(_ args: [String]) throws -> (Int32, String, String) {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: binPath)
                p.arguments = args
                var env = ProcessInfo.processInfo.environment
                env["HOME"] = fakeHome.path
                env["TMPDIR"] = tmpDir.path
                env["CORRIDOR_CONFIG_DIR"] = cfgDir.path
                env["CORRIDOR_SKIP_SYSTEM_APP_DETECT"] = "1"
                p.environment = env
                let outPipe = Pipe()
                let errPipe = Pipe()
                p.standardOutput = outPipe
                p.standardError = errPipe
                try p.run()
                p.waitUntilExit()
                let out = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                let err = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                return (p.terminationStatus, out, err)
            }

            // 1. Empty home without installed clients: 0 ghost dotfiles, real executable commandPath, opt-in memory = false
            let (up0Code, up0Out, up0Err) = try runCLI([
                "up", "--workspace", "~/Projects/demo", "--config-dir", cfgDir.path, "--no-dashboard"
            ])
            try checkEqual(up0Code, 0, "corridor up failed: \(up0Err)")
            let up0JSON = try JSONSerialization.jsonObject(with: Data(up0Out.utf8)) as? [String: Any]
            try checkEqual(up0JSON?["ok"] as? Bool, true)
            try checkEqual(up0JSON?["enableWorkspaceMemory"] as? Bool, false, "Workspace memory must default to opt-in false")
            try checkEqual((up0JSON?["clients"] as? [[String: Any]])?.count, 0, "Empty home must not create uninstalled client dotfiles")
            let resolvedCmdPath = (up0JSON?["commandPath"] as? String) ?? ""
            try check(FileManager.default.isExecutableFile(atPath: resolvedCmdPath), "Resolved commandPath must exist on disk")

            // 2. Simulate installed Cursor (.cursor dir) + --enable-memory and verify .bak backups on second run
            try FileManager.default.createDirectory(at: fakeHome.appendingPathComponent(".cursor"), withIntermediateDirectories: true)
            let (up1Code, up1Out, _) = try runCLI([
                "up", "--workspace", "~/Projects/demo", "--config-dir", cfgDir.path, "--enable-memory", "--no-dashboard"
            ])
            try checkEqual(up1Code, 0)
            let up1JSON = try JSONSerialization.jsonObject(with: Data(up1Out.utf8)) as? [String: Any]
            try checkEqual(up1JSON?["enableWorkspaceMemory"] as? Bool, true)
            try checkEqual((up1JSON?["clients"] as? [[String: Any]])?.count, 1)

            let (up2Code, _, _) = try runCLI([
                "up", "--workspace", "~/Projects/demo", "--config-dir", cfgDir.path, "--enable-memory", "--no-dashboard"
            ])
            try checkEqual(up2Code, 0)
            let backups = (try? FileManager.default.contentsOfDirectory(atPath: cfgDir.appendingPathComponent("backups").path)) ?? []
            try check(!backups.isEmpty, "Re-running corridor up on existing client config must write .bak backup")

            // 3. Blocker 4: corridor permissions and corridor permissions --mock --prompt must dispatch to CLIRunner OS check, not permissions.list
            let (permMockCode, permMockOut, _) = try runCLI(["--mock", "permissions", "--prompt"])
            try checkEqual(permMockCode, 0, "--mock permissions --prompt must execute CLIRunner check")
            let permJSON = try JSONSerialization.jsonObject(with: Data(permMockOut.utf8)) as? [String: Any]
            try checkEqual(permJSON?["command"] as? String, "permissions", "permissions --prompt must return OS Accessibility command envelope, not permissions.list")
            try checkEqual((permJSON?["data"] as? [String: Any])?["accessibility"] as? String, "granted")

            // 5. Leading-dash --arg-prefix -m & PEM KEY-1 & revoke-all tool degradation
            let (grantDashCode, grantDashOut, _) = try runCLI([
                "permissions", "grant", "--scope", "command_prefix", "--target", "python3", "--arg-prefix", "-m", "--config-dir", cfgDir.path
            ])
            try checkEqual(grantDashCode, 0)
            let grantDashJSON = try JSONSerialization.jsonObject(with: Data(grantDashOut.utf8)) as? [String: Any]
            try checkEqual((grantDashJSON?["allowedArgPrefix"] as? [String]) ?? [], ["-m"])

            let pemSample = "-----BEGIN PRIVATE KEY----- synthetic_test_material"
            let (pemCode, pemOut, pemErr) = try runCLI([
                "memory", "set", "--key", "pem_probe", "--value", pemSample, "--config-dir", cfgDir.path
            ])
            try checkEqual(pemCode, 78)
            try check(pemErr.contains("ERR_MEMORY_SECRET_REJECTED"))
            try check(!pemOut.contains("synthetic_test_material") && !pemErr.contains("synthetic_test_material"))

            let (revAllCode, _, _) = try runCLI(["permissions", "revoke-all", "--config-dir", cfgDir.path])
            try checkEqual(revAllCode, 0)
            let postRevoke = try CommanderBootstrapProbe.toolCountAfterRevoke(
                binPath: binPath, fakeHome: fakeHome, tmpDir: tmpDir, cfgDir: cfgDir
            )
            try checkEqual(postRevoke, 17, "After revoke-all, corridor up args must degrade cleanly to 17 tools")
        }
    }

    runner.run("v1.3 BLOCKER-01: MCPServerEngine wire-level processMessage routes corridor_memory_* and refuses grant mutations") {
        try withTempDir { dir in
            let cfgDir = dir.appendingPathComponent("cfg", isDirectory: true)
            let ws = dir.appendingPathComponent("workspace", isDirectory: true)
            try FileManager.default.createDirectory(at: ws, withIntermediateDirectories: true)
            let approvals = try ApprovalStore(baseDirectory: dir.appendingPathComponent("approvals"))
            let mem = try WorkspaceMemoryStore(baseDirectory: cfgDir)
            let pack = try CommanderMCPToolPack(
                config: CommanderProfileConfig(allowRoots: [ws.path], enableWorkspaceMemory: true, usePermissionGrants: true),
                commanderDriver: MockCommanderDriver(),
                approvalStore: approvals,
                permissionLedger: try PermissionGrantLedger(baseDirectory: cfgDir),
                memoryStore: mem
            )
            let service = try DesktopService(driver: MockAccessibilityDriver(), approvalStore: approvals)
            let engine = MCPServerEngine(service: service, extensionPack: pack)

            func rpc(_ obj: [String: Any]) throws -> [String: Any] {
                let req = try JSONSerialization.data(withJSONObject: obj)
                guard let respData = engine.processMessage(data: req),
                      let resp = try JSONSerialization.jsonObject(with: respData) as? [String: Any] else {
                    throw TestFailure("Expected JSON-RPC response frame")
                }
                return resp
            }

            func toolPayload(_ resp: [String: Any]) throws -> (isError: Bool, body: [String: Any]) {
                guard let res = resp["result"] as? [String: Any],
                      let isErr = res["isError"] as? Bool,
                      let content = res["content"] as? [[String: Any]],
                      let txt = content.first?["text"] as? String,
                      let body = try JSONSerialization.jsonObject(with: Data(txt.utf8)) as? [String: Any] else {
                    throw TestFailure("Malformed tools/call result: \(resp)")
                }
                return (isErr, body)
            }

            _ = try rpc(["jsonrpc": "2.0", "id": 1, "method": "initialize", "params": ["protocolVersion": "2025-06-18"]])
            _ = engine.processMessage(data: try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "method": "notifications/initialized"]))

            let listResp = try rpc(["jsonrpc": "2.0", "id": 2, "method": "tools/list"])
            let listed = ((listResp["result"] as? [String: Any])?["tools"] as? [[String: Any]]) ?? []
            try checkEqual(listed.count, 34, "Expected 34 tools over MCPServerEngine")

            let (upErr, upBody) = try toolPayload(rpc([
                "jsonrpc": "2.0", "id": 3, "method": "tools/call",
                "params": ["name": "corridor_memory_upsert", "arguments": ["key": "test_cmd", "value": "pytest -q"]]
            ]))
            try check(!upErr, "corridor_memory_upsert must succeed over MCPServerEngine: \(upBody)")
            try checkEqual(upBody["ok"] as? Bool, true)

            let (lsErr, lsBody) = try toolPayload(rpc([
                "jsonrpc": "2.0", "id": 4, "method": "tools/call",
                "params": ["name": "corridor_memory_list", "arguments": [:]]
            ]))
            try check(!lsErr)
            let entries = ((lsBody["data"] as? [String: Any])?["entries"] as? [[String: Any]]) ?? []
            try checkEqual(entries.count, 1)

            let (delErr, delBody) = try toolPayload(rpc([
                "jsonrpc": "2.0", "id": 5, "method": "tools/call",
                "params": ["name": "corridor_memory_delete", "arguments": ["key": "test_cmd"]]
            ]))
            try check(!delErr)
            try checkEqual((delBody["data"] as? [String: Any])?["deleted"] as? Bool, true)

            for forbiddenName in ["corridor_permissions_grant", "corridor_grant_create", "grants_write"] {
                let (gErr, gBody) = try toolPayload(rpc([
                    "jsonrpc": "2.0", "id": 7, "method": "tools/call",
                    "params": ["name": forbiddenName, "arguments": [:]]
                ]))
                try check(gErr, "\(forbiddenName) must fail closed")
                try checkEqual(gBody["error_code"] as? String, "ERR_GRANT_MCP_MUTATION_FORBIDDEN")
            }
        }
    }

    runner.run("v1.3 Golden Security Vectors: Swift matches canonical HMAC, Interpreter, KEY-1, Preimage, & 18-Field Audit Chain") {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let vecURL = repoRoot.appendingPathComponent("Fixtures/governance/corridor-v1.3-security-vectors.json")
        let rawData = try Data(contentsOf: vecURL)
        guard let root = try JSONSerialization.jsonObject(with: rawData) as? [String: Any] else {
            throw TestFailure("Malformed corridor-v1.3-security-vectors.json")
        }
        try checkEqual(root["schemaVersion"] as? String, "corridor.security-vectors.v1")

        guard let hmacObj = root["hmacLedger"] as? [String: Any],
              let keyHex = hmacObj["keyHex"] as? String,
              let grantDicts = hmacObj["grants"] as? [[String: Any]],
              let expectedLedgerMac = hmacObj["expectedLedgerHmacSha256"] as? String else {
            throw TestFailure("Missing hmacLedger vectors")
        }
        var keyBytes: [UInt8] = []
        var idx = keyHex.startIndex
        while idx < keyHex.endIndex {
            let nxt = keyHex.index(idx, offsetBy: 2)
            keyBytes.append(UInt8(keyHex[idx..<nxt], radix: 16)!)
            idx = nxt
        }
        let keyData = Data(keyBytes)
        var builtGrants: [PermissionGrant] = []
        for gd in grantDicts {
            let g = PermissionGrant(
                grantId: gd["grantId"] as! String,
                scope: PermissionGrantScope(rawValue: gd["scope"] as! String)!,
                target: gd["target"] as! String,
                allowedArgPrefix: (gd["allowedArgPrefix"] as? [String]) ?? [],
                issuedBy: PermissionGrantIssuer(rawValue: gd["issuedBy"] as! String)!,
                createdAt: (gd["createdAt"] as! NSNumber).doubleValue,
                expiresAt: (gd["expiresAt"] as! NSNumber).doubleValue,
                revokedAt: (gd["revokedAt"] as? NSNumber)?.doubleValue,
                recordHmacSha256: gd["recordHmacSha256"] as! String
            )
            try checkEqual(g.canonicalSigningString, gd["canonicalSigningString"] as? String)
            try checkEqual(PermissionGrantLedger.hmacSHA256Hex(message: g.canonicalSigningString, key: keyData), g.recordHmacSha256)
            builtGrants.append(g)
        }
        try checkEqual(PermissionGrantLedger.computeLedgerMac(grants: builtGrants, key: keyData), expectedLedgerMac)

        guard let auditObj = root["auditChainVectors"] as? [String: Any],
              let auditEvents = auditObj["events"] as? [[String: Any]] else {
            throw TestFailure("Missing auditChainVectors")
        }
        for ev in auditEvents {
            let computed = AuditEvent.computeEventHash(
                eventId: ev["eventId"] as! String,
                sequenceNumber: UInt64((ev["sequenceNumber"] as! NSNumber).uint64Value),
                eventType: AuditEventType(rawValue: ev["eventType"] as! String)!,
                timestampIso: ev["timestampIso"] as! String,
                tenantId: ev["tenantId"] as! String,
                spaceId: ev["spaceId"] as! String,
                conversationId: ev["conversationId"] as! String,
                turnId: ev["turnId"] as! String,
                runId: ev["runId"] as! String,
                agentId: ev["agentId"] as! String,
                correlationId: ev["correlationId"] as! String,
                toolName: ev["toolName"] as! String,
                action: ev["action"] as! String,
                targetDigest: ev["targetDigest"] as? String,
                argumentsDigest: ev["argumentsDigest"] as? String,
                outcome: ev["outcome"] as! String,
                errorCode: ev["errorCode"] as? String,
                previousEventHash: ev["previousEventHash"] as! String
            )
            try checkEqual(computed, ev["eventHash"] as? String)
        }
    }

    runner.run("v1.3 QA Update: LaconIQCorridorApp 1.3.0 self-test (skipped when the app source is absent)") {
        try withTempDir { dir in
            let binPath = URL(fileURLWithPath: CommandLine.arguments[0])
                .deletingLastPathComponent()
                .appendingPathComponent("laconiq-corridor")
                .path
            guard FileManager.default.isExecutableFile(atPath: binPath) else { return }

            let fakeHome = dir.appendingPathComponent("fakehome", isDirectory: true)
            let tmpDir = dir.appendingPathComponent("tmp", isDirectory: true)
            let cfgDir = dir.appendingPathComponent("cfg", isDirectory: true)
            let wsDir = fakeHome.appendingPathComponent("Projects/demo", isDirectory: true)
            try FileManager.default.createDirectory(at: wsDir, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            _ = chmod(tmpDir.path, mode_t(0o700))

            func runCLI(_ args: [String]) throws -> (Int32, String, String) {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: binPath)
                p.arguments = args
                var env = ProcessInfo.processInfo.environment
                env["HOME"] = fakeHome.path
                env["TMPDIR"] = tmpDir.path
                env["CORRIDOR_CONFIG_DIR"] = cfgDir.path
                env["CORRIDOR_SKIP_SYSTEM_APP_DETECT"] = "1"
                p.environment = env
                let outP = Pipe(), errP = Pipe()
                p.standardOutput = outP
                p.standardError = errP
                try p.run()
                p.waitUntilExit()
                return (
                    p.terminationStatus,
                    String(data: outP.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "",
                    String(data: errP.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                )
            }

            // 3. Compile and self-test standalone LaconIQCorridorApp.swift (1.3.0, detected-only client wiring, 0 ghost dotfiles)
            let repoRoot = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
            let appSrc = repoRoot.appendingPathComponent("scripts/macos-app/LaconIQCorridorApp.swift")
            if FileManager.default.fileExists(atPath: appSrc.path),
               FileManager.default.isExecutableFile(atPath: "/usr/bin/swiftc") {
                let fakeAppRoot = dir.appendingPathComponent("LaconIQ Corridor.app/Contents", isDirectory: true)
                let macosDir = fakeAppRoot.appendingPathComponent("MacOS", isDirectory: true)
                let resBinDir = fakeAppRoot.appendingPathComponent("Resources/bin", isDirectory: true)
                try FileManager.default.createDirectory(at: macosDir, withIntermediateDirectories: true)
                try FileManager.default.createDirectory(at: resBinDir, withIntermediateDirectories: true)
                try FileManager.default.copyItem(atPath: binPath, toPath: resBinDir.appendingPathComponent("laconiq-corridor").path)
                _ = symlink("laconiq-corridor", resBinDir.appendingPathComponent("corridor").path)

                let appBin = macosDir.appendingPathComponent("LaconIQCorridorApp")
                let compile = Process()
                compile.executableURL = URL(fileURLWithPath: "/usr/bin/swiftc")
                compile.arguments = ["-O", "-framework", "Cocoa", "-framework", "ApplicationServices", appSrc.path, "-o", appBin.path]
                compile.standardOutput = Pipe()
                let compErrPipe = Pipe()
                compile.standardError = compErrPipe
                try compile.run()
                compile.waitUntilExit()
                let compErr = String(data: compErrPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                try checkEqual(compile.terminationStatus, 0, "LaconIQCorridorApp.swift failed to compile: \(compErr)")

                let stProc = Process()
                stProc.executableURL = appBin
                stProc.arguments = ["--self-test"]
                let stOutP = Pipe()
                stProc.standardOutput = stOutP
                stProc.standardError = Pipe()
                try stProc.run()
                stProc.waitUntilExit()
                try checkEqual(stProc.terminationStatus, 0)
                let stRaw = String(data: stOutP.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                let stJSON = try JSONSerialization.jsonObject(with: Data(stRaw.utf8)) as? [String: Any]
                try checkEqual(stJSON?["ok"] as? Bool, true)
                try checkEqual(stJSON?["version"] as? String, "1.3.1", "LaconIQCorridorApp must report version 1.3.1")

                let emptyAppHome = dir.appendingPathComponent("app-empty-home", isDirectory: true)
                try FileManager.default.createDirectory(at: emptyAppHome, withIntermediateDirectories: true)
                let cfgProc = Process()
                cfgProc.executableURL = appBin
                cfgProc.arguments = ["--test-configure-home", emptyAppHome.path, "--detected-only"]
                var appEnv = ProcessInfo.processInfo.environment
                appEnv["HOME"] = emptyAppHome.path
                cfgProc.environment = appEnv
                let cfgOutP = Pipe()
                cfgProc.standardOutput = cfgOutP
                cfgProc.standardError = Pipe()
                try cfgProc.run()
                cfgProc.waitUntilExit()
                try checkEqual(cfgProc.terminationStatus, 0)
                let cfgRaw = String(data: cfgOutP.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                let cfgJSON = try JSONSerialization.jsonObject(with: Data(cfgRaw.utf8)) as? [String: Any]
                try checkEqual(cfgJSON?["configured"] as? Int, 0, "Detected-only app config must create 0 ghost dotfiles")
            }
        }
    }
}

private enum CommanderBootstrapProbe {
    static func toolCountAfterRevoke(binPath: String, fakeHome: URL, tmpDir: URL, cfgDir: URL) throws -> Int {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: binPath)
        p.arguments = ["--mock", "--profile", "commander", "--use-grants", "--enable-memory", "mcp"]
        var env = ProcessInfo.processInfo.environment
        env["HOME"] = fakeHome.path
        env["TMPDIR"] = tmpDir.path
        env["CORRIDOR_CONFIG_DIR"] = cfgDir.path
        p.environment = env
        let inPipe = Pipe()
        let outPipe = Pipe()
        p.standardInput = inPipe
        p.standardOutput = outPipe
        p.standardError = Pipe()
        try p.run()
        let frames = [
            #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#,
            #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#,
            #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#
        ].joined(separator: "\n") + "\n"
        inPipe.fileHandleForWriting.write(Data(frames.utf8))
        try? inPipe.fileHandleForWriting.close()
        p.waitUntilExit()
        let out = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        for line in out.split(separator: "\n") {
            if let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
               (obj["id"] as? Int) == 2,
               let tools = (obj["result"] as? [String: Any])?["tools"] as? [[String: Any]] {
                return tools.count
            }
        }
        return -1
    }
}
