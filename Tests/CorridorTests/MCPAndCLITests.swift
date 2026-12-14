import Foundation
import LaconiqCore
import LaconiqMock

private func sendRPC(_ engine: MCPServerEngine, _ object: [String: Any]) throws -> [String: Any]? {
    let data = try JSONSerialization.data(withJSONObject: object)
    guard let respData = engine.processMessage(data: data) else { return nil }
    return try JSONSerialization.jsonObject(with: respData) as? [String: Any]
}

private func decodeToolCallPayload(_ rpcResponse: [String: Any]?) throws -> (isError: Bool, payload: [String: Any]) {
    guard let resp = rpcResponse,
          let result = resp["result"] as? [String: Any],
          let isError = result["isError"] as? Bool,
          let content = result["content"] as? [[String: Any]],
          let text = content.first?["text"] as? String,
          let textData = text.data(using: .utf8),
          let payload = try JSONSerialization.jsonObject(with: textData) as? [String: Any] else {
        throw TestFailure("Malformed tools/call RPC response: \(String(describing: rpcResponse))")
    }
    return (isError, payload)
}

private func findRefInJSON(_ any: Any, identifier: String) -> String? {
    if let dict = any as? [String: Any] {
        if (dict["identifier"] as? String) == identifier,
           let ref = (dict["ref_id"] as? String) ?? (dict["refId"] as? String) {
            return ref
        }
        for val in dict.values {
            if let found = findRefInJSON(val, identifier: identifier) { return found }
        }
    } else if let arr = any as? [Any] {
        for item in arr {
            if let found = findRefInJSON(item, identifier: identifier) { return found }
        }
    }
    return nil
}

public func registerMCPAndCLITests(_ runner: TestRunner) {
    runner.run("MCPServerEngine enforces lifecycle, closed schema gaps, focus approval retry, and audit chain") {
        try withTempDir { dir in
            let mock = MockAccessibilityDriver()
            let service = try DesktopService(
                driver: mock,
                referenceStore: ReferenceStore(configuration: ReferenceStoreConfiguration(baseDirectory: dir)),
                approvalStore: try ApprovalStore(baseDirectory: dir.appendingPathComponent("approvals")),
                sessionLockManager: SessionLockManager(baseDirectory: dir),
                configuration: DesktopServiceConfiguration(requireApprovalForMutations: true, allowPhysicalKeyboard: true)
            )
            let emitter = try AuditEmitter(auditFileURL: dir.appendingPathComponent("audit.jsonl"))
            let engine = MCPServerEngine(service: service, auditEmitter: emitter)

            // Malformed JSON -> -32700
            let parseErrData = engine.processMessage(data: Data("{bad json".utf8))!
            let parseErr = try JSONSerialization.jsonObject(with: parseErrData) as? [String: Any]
            try checkEqual((parseErr?["error"] as? [String: Any])?["code"] as? Int, -32700)

            // Pre-initialize tools/list blocked -> -32002, while ping succeeds
            let preInit = try sendRPC(engine, ["jsonrpc": "2.0", "id": 1, "method": "tools/list"])
            try checkEqual((preInit?["error"] as? [String: Any])?["code"] as? Int, -32002)
            let pingResp = try sendRPC(engine, ["jsonrpc": "2.0", "id": 2, "method": "ping"])
            try check(pingResp?["result"] != nil)

            // Initialize + notification
            let initResp = try sendRPC(engine, [
                "jsonrpc": "2.0",
                "id": 3,
                "method": "initialize",
                "params": ["protocolVersion": "2025-06-18"]
            ])
            try checkEqual((initResp?["result"] as? [String: Any])?["protocolVersion"] as? String, "2025-06-18")
            let notifResp = try sendRPC(engine, ["jsonrpc": "2.0", "method": "notifications/initialized"])
            try check(notifResp == nil)

            // tools/list schema checks
            let listResp = try sendRPC(engine, ["jsonrpc": "2.0", "id": 4, "method": "tools/list"])
            guard let tools = (listResp?["result"] as? [String: Any])?["tools"] as? [[String: Any]] else {
                throw TestFailure("Missing tools array in tools/list")
            }
            try checkEqual(tools.count, 17)
            let byName = Dictionary(uniqueKeysWithValues: tools.compactMap { t -> (String, [String: Any])? in
                guard let n = t["name"] as? String else { return nil }
                return (n, t)
            })

            let focusProps = (byName["desktop_focus"]?["inputSchema"] as? [String: Any])?["properties"] as? [String: Any]
            try check(focusProps?["approval_ticket"] != nil, "desktop_focus schema must declare approval_ticket")
            let snapProps = (byName["desktop_snapshot"]?["inputSchema"] as? [String: Any])?["properties"] as? [String: Any]
            try check(snapProps?["window"] != nil, "desktop_snapshot schema must declare window")
            let clickProps = (byName["desktop_click"]?["inputSchema"] as? [String: Any])?["properties"] as? [String: Any]
            try check(clickProps?["headed"] != nil, "desktop_click schema must declare headed")
            let findProps = (byName["desktop_find_elements"]?["inputSchema"] as? [String: Any])?["properties"] as? [String: Any]
            let limitProp = findProps?["limit"] as? [String: Any]
            try checkEqual(limitProp?["minimum"] as? Int, 1)
            try checkEqual(limitProp?["maximum"] as? Int, 200)

            // Self-approval over MCP forbidden
            let selfApprove = try decodeToolCallPayload(try sendRPC(engine, [
                "jsonrpc": "2.0", "id": 5, "method": "tools/call",
                "params": ["name": "desktop_approve_ticket", "arguments": ["ticket_id": "t1"]]
            ]))
            try checkEqual(selfApprove.isError, true)
            try checkEqual(selfApprove.payload["error_code"] as? String, "UNSUPPORTED_OPERATION")

            // Snapshot + desktop_focus two-turn approval flow via MCP
            let snapCall = try decodeToolCallPayload(try sendRPC(engine, [
                "jsonrpc": "2.0", "id": 6, "method": "tools/call",
                "params": ["name": "desktop_snapshot", "arguments": ["app": "MockEditor", "max_elements": 5000]]
            ]))
            try checkEqual(snapCall.isError, false)
            guard let editorRef = findRefInJSON(snapCall.payload, identifier: "text_editor") else {
                throw TestFailure("Missing text_editor ref in MCP snapshot")
            }

            let focusTurn1 = try decodeToolCallPayload(try sendRPC(engine, [
                "jsonrpc": "2.0", "id": 7, "method": "tools/call",
                "params": ["name": "desktop_focus", "arguments": ["ref": editorRef]]
            ]))
            try checkEqual(focusTurn1.isError, false)
            try checkEqual(focusTurn1.payload["status"] as? String, "approval_required")
            guard let ticketId = focusTurn1.payload["ticketId"] as? String else {
                throw TestFailure("Missing ticketId on desktop_focus approval_required")
            }

            _ = try service.approveTicket(ticketId: ticketId, approvedBy: "test_operator")
            let focusTurn2 = try decodeToolCallPayload(try sendRPC(engine, [
                "jsonrpc": "2.0", "id": 8, "method": "tools/call",
                "params": ["name": "desktop_focus", "arguments": ["ref": editorRef, "approval_ticket": ticketId]]
            ]))
            try checkEqual(focusTurn2.isError, false)
            try checkEqual(focusTurn2.payload["ok"] as? Bool, true)
            try checkEqual(focusTurn2.payload["command"] as? String, "focus")

            let auditCheck = try emitter.verifyAuditLogIntegrity()
            try checkEqual(auditCheck.isValid, true)
            try check(auditCheck.eventCount >= 5)
        }
    }

    runner.run("CLIRunner executes version, snapshot, two-step focus approval, press guardrail, audit-verify, and cleanup") {
        let mock = MockAccessibilityDriver()
        var outChunks: [String] = []
        let runnerCLI = CLIRunner(
            driver: mock,
            stdoutWriter: { outChunks.append($0) },
            stderrWriter: { _ in }
        )

        func runCLI(_ args: [String]) throws -> (code: Int32, json: [String: Any]) {
            outChunks.removeAll()
            let code = runnerCLI.execute(arguments: ["corridor"] + args)
            let joined = outChunks.joined(separator: "\n")
            guard let data = joined.data(using: .utf8),
                  let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw TestFailure("CLI output was not JSON object for \(args): \(joined)")
            }
            return (code, obj)
        }

        let ver = try runCLI(["version"])
        try checkEqual(ver.code, 0)
        try checkEqual((ver.json["data"] as? [String: Any])?["package"] as? String, "laconiq-corridor")

        let snap = try runCLI(["snapshot", "--app", "MockEditor", "--session", "cli_test"])
        try checkEqual(snap.code, 0)
        guard let ref = findRefInJSON(snap.json, identifier: "text_editor") else {
            throw TestFailure("Missing text_editor ref in CLI snapshot")
        }

        let focus1 = try runCLI(["focus", ref, "--session", "cli_test"])
        try checkEqual(focus1.code, 5)
        try checkEqual(focus1.json["status"] as? String, "approval_required")
        guard let ticketId = focus1.json["ticketId"] as? String else {
            throw TestFailure("Missing ticketId from CLI focus")
        }

        let approved = try runCLI(["approve", ticketId])
        try checkEqual(approved.code, 0)

        let focus2 = try runCLI(["focus", ref, "--approval-ticket", ticketId, "--session", "cli_test"])
        try checkEqual(focus2.code, 0)
        try checkEqual(focus2.json["ok"] as? Bool, true)
        try checkEqual(focus2.json["command"] as? String, "focus")

        let blocked = try runCLI(["press", "cmd+q", "--app", "MockEditor"])
        try checkEqual(blocked.code, 1)
        try checkEqual(blocked.json["code"] as? String, "DESTRUCTIVE_SHORTCUT_BLOCKED")

        // Seed default audit log inside isolated TMPDIR and verify via CLI audit-verify
        let emitter = try AuditEmitter()
        _ = try emitter.emit(eventType: .toolCompleted, toolName: "desktop_status", action: "status", context: nil, outcome: "completed")
        let auditVer = try runCLI(["audit-verify"])
        try checkEqual(auditVer.code, 0)
        try checkEqual((auditVer.json["data"] as? [String: Any])?["isValid"] as? Bool, true)

        let cleaned = try runCLI(["cleanup"])
        try checkEqual(cleaned.code, 0)
        try checkEqual(cleaned.json["ok"] as? Bool, true)
    }
}
