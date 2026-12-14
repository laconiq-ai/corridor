import Foundation
import LaconiqCore
import LaconiqMock
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

private func makeScopedService(
    in dir: URL,
    scope: ApprovalScope
) throws -> (MockAccessibilityDriver, DesktopService, SessionApprovalStore) {
    let driver = MockAccessibilityDriver()
    let store = SessionApprovalStore(baseDirectory: dir)
    let service = try DesktopService(
        driver: driver,
        referenceStore: ReferenceStore(configuration: ReferenceStoreConfiguration(baseDirectory: dir)),
        approvalStore: try ApprovalStore(baseDirectory: dir.appendingPathComponent("approvals")),
        sessionLockManager: SessionLockManager(baseDirectory: dir),
        sessionApprovalStore: store,
        configuration: DesktopServiceConfiguration(
            requireApprovalForMutations: true,
            allowPhysicalKeyboard: true,
            approvalScope: scope
        )
    )
    return (driver, service, store)
}

private func node(_ root: UIElementNode, _ identifier: String) throws -> UIElementNode {
    func find(_ n: UIElementNode) -> UIElementNode? {
        if n.identifier == identifier { return n }
        for c in n.children { if let f = find(c) { return f } }
        return nil
    }
    guard let found = find(root) else { throw TestFailure("Missing element \(identifier)") }
    return found
}

private func ticketOf(_ res: ServiceActionResult) throws -> ApprovalTicket {
    if case .approvalRequired(let t) = res { return t }
    throw TestFailure("Expected approval to be required, got \(res)")
}

private func isExecuted(_ res: ServiceActionResult) -> Bool {
    if case .executed = res { return true }
    return false
}

private func approveAndRunClick(_ service: DesktopService, ticket: ApprovalTicket, refId: String) throws {
    _ = try service.approveTicket(ticketId: ticket.ticketId, approvedBy: "test_operator")
    _ = try service.executeTicket(
        ticketId: ticket.ticketId,
        expectedAction: "click",
        expectedRefId: refId,
        expectedArguments: ["refId": refId, "headed": "false"],
        sessionId: "default", callerId: nil, spaceId: nil
    )
}

private func rpc(_ engine: MCPServerEngine, _ object: [String: Any]) throws -> [String: Any]? {
    let data = try JSONSerialization.data(withJSONObject: object)
    guard let resp = engine.processMessage(data: data) else { return nil }
    return try JSONSerialization.jsonObject(with: resp) as? [String: Any]
}

private func toolPayload(_ resp: [String: Any]?) throws -> [String: Any] {
    guard let result = resp?["result"] as? [String: Any],
          let content = result["content"] as? [[String: Any]],
          let text = content.first?["text"] as? String,
          let payload = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
        throw TestFailure("Malformed tools/call response: \(String(describing: resp))")
    }
    return payload
}

private func refIn(_ any: Any, identifier: String) -> String? {
    if let dict = any as? [String: Any] {
        if (dict["identifier"] as? String) == identifier,
           let ref = (dict["ref_id"] as? String) ?? (dict["refId"] as? String) {
            return ref
        }
        for v in dict.values { if let f = refIn(v, identifier: identifier) { return f } }
    } else if let arr = any as? [Any] {
        for v in arr { if let f = refIn(v, identifier: identifier) { return f } }
    }
    return nil
}

public func registerSessionApprovalTests(_ runner: TestRunner) {
    runner.run("Storage folder without TMPDIR is the per-user temp folder, so launchd jobs and Terminal agree") {
        let withTmp = CorridorIdentity.resolvedTemporaryRootPath(environment: ["TMPDIR": "/some/where"])
        try checkEqual(withTmp, "/some/where")
        let without = CorridorIdentity.resolvedTemporaryRootPath(environment: [:])
        #if canImport(Darwin)
        guard let expected = CorridorIdentity.darwinUserTemporaryDirectory() else {
            throw TestFailure("confstr gave no per-user temp folder")
        }
        try checkEqual(without, expected)
        try check(without != "/tmp", "Expected the per-user temp folder, not /tmp")
        // launchd may hand a job TMPDIR=/tmp; that is the shared folder, so it also falls back.
        for shared in ["/tmp", "/tmp/", "/private/tmp", "/private/tmp/", "/var/tmp"] {
            try checkEqual(CorridorIdentity.resolvedTemporaryRootPath(environment: ["TMPDIR": shared]), expected)
        }
        try checkEqual(CorridorIdentity.resolvedTemporaryRootPath(environment: ["TMPDIR": "/tmpx"]), "/tmpx")
        #else
        try checkEqual(without, "/tmp")
        #endif
    }

    runner.run("Approval mode parses session and strict spellings, environment wins") {
        try checkEqual(ApprovalScope.parse("session"), .session)
        try checkEqual(ApprovalScope.parse("Per-Session"), .session)
        try checkEqual(ApprovalScope.parse("per-click"), .perAction)
        try checkEqual(ApprovalScope.parse("strict"), .perAction)
        try checkEqual(ApprovalScope.parse("sometimes"), nil)
        try checkEqual(ApprovalScope.resolvedDefault(environment: ["CORRIDOR_APPROVAL_MODE": "per-action"]), .perAction)
        try checkEqual(ApprovalScope.resolvedDefault(environment: ["CORRIDOR_APPROVAL_MODE": "session"]), .session)
    }

    runner.run("Secure fields and broad-reach apps always ask, ordinary apps may be covered") {
        let editor = ElementLocator(refId: "@e1", targetPid: 1, bundleId: "com.example.notes", role: "AXButton")
        try checkEqual(SessionApprovalPolicy.alwaysAskReason(for: editor), nil)
        try checkEqual(SessionApprovalPolicy.appKey(for: editor), "com.example.notes")
        let secure = ElementLocator(refId: "@e2", targetPid: 1, bundleId: "com.example.notes", role: "AXTextField", subrole: "AXSecureTextField")
        try checkEqual(SessionApprovalPolicy.alwaysAskReason(for: secure), "secure_field")
        let flagged = ElementLocator(refId: "@e3", targetPid: 1, bundleId: "com.example.notes", role: "AXTextField", isSecure: true)
        try checkEqual(SessionApprovalPolicy.alwaysAskReason(for: flagged), "secure_field")
        for bundle in ["com.apple.Terminal", "com.googlecode.iterm2", "com.microsoft.VSCode", "com.apple.finder",
                       "com.apple.systempreferences", "com.1password.1password", "com.apple.keychainaccess"] {
            let loc = ElementLocator(refId: "@b", targetPid: 2, bundleId: bundle, role: "AXButton")
            try checkEqual(SessionApprovalPolicy.alwaysAskReason(for: loc), "broad_reach_app", bundle)
        }
        let noBundle = ElementLocator(refId: "@n", targetPid: 77, bundleId: nil, processStartTime: 123.9, role: "AXButton")
        try checkEqual(SessionApprovalPolicy.appKey(for: noBundle), "pid:77:123")
    }

    runner.run("Session approval: one approval covers later actions in the same app, not other apps or secure fields") {
        try withTempDir { dir in
            let (_, service, store) = try makeScopedService(in: dir, scope: .session)
            let snap = try service.snapshot(app: "MockEditor")
            let save = try node(snap.tree, "btn_save")
            let editor = try node(snap.tree, "text_editor")
            let password = try node(snap.tree, "field_password")

            let first = try ticketOf(try service.click(refId: save.refId, headed: false, sessionId: nil))
            try checkEqual(first.metadata["approvalScope"], "session")
            try checkEqual(first.metadata["approvalApp"], "com.laconiq.mock.editor")
            try check(store.listActive().isEmpty, "No grant before the approved action runs")
            try approveAndRunClick(service, ticket: first, refId: save.refId)
            try checkEqual(store.listActive().count, 1)

            // Same app, same session: no new ticket.
            try check(isExecuted(try service.click(refId: save.refId, headed: false, sessionId: nil)), "second click should run")
            try check(isExecuted(try service.setValue(refId: editor.refId, value: "Hello", sessionId: nil)), "setValue should run")
            try check(isExecuted(try service.focus(refId: editor.refId, sessionId: nil)), "focus should run")
            try check(isExecuted(try service.press(combo: "cmd+s", app: "MockEditor", windowId: nil, sessionId: nil)), "press should run")
            try check((store.listActive().first?.uses ?? 0) >= 4)

            // Destructive shortcuts stay blocked even with a session approval.
            try checkThrows({ try service.press(combo: "cmd+q", app: "MockEditor", windowId: nil, sessionId: nil) }, as: ServiceError.self)

            // Secure field in the same app: asks, and the ticket says it covers one action.
            let pw = try ticketOf(try service.click(refId: password.refId, headed: false, sessionId: nil))
            try checkEqual(pw.metadata["approvalScope"], "action")
            try checkEqual(pw.metadata["approvalAlwaysAsk"], "secure_field")

            // Another app: asks.
            let settingsSnap = try service.snapshot(app: "MockSettings")
            let user = try node(settingsSnap.tree, "field_username")
            _ = try ticketOf(try service.setValue(refId: user.refId, value: "x", sessionId: nil))

            // Another desktop session: asks.
            let otherSnap = try service.snapshot(app: "MockEditor", options: .default, sessionId: "other")
            let otherSave = try node(otherSnap.tree, "btn_save")
            _ = try ticketOf(try service.click(refId: otherSave.refId, headed: false, sessionId: "other"))

            // Stop ends it.
            try checkEqual(try store.stop(grantId: nil, by: "test"), 1)
            _ = try ticketOf(try service.click(refId: save.refId, headed: false, sessionId: nil))
        }
    }

    runner.run("Per-action mode asks for every action and never records a session approval") {
        try withTempDir { dir in
            let (_, service, store) = try makeScopedService(in: dir, scope: .perAction)
            let snap = try service.snapshot(app: "MockEditor")
            let save = try node(snap.tree, "btn_save")
            let first = try ticketOf(try service.click(refId: save.refId, headed: false, sessionId: nil))
            try checkEqual(first.metadata["approvalScope"], "action")
            try approveAndRunClick(service, ticket: first, refId: save.refId)
            try check(store.listAll().isEmpty)
            _ = try ticketOf(try service.click(refId: save.refId, headed: false, sessionId: nil))
        }
    }

    runner.run("A session approval ends after 30 idle minutes or 8 hours, and only serves the same lock holder") {
        try withTempDir { dir in
            let store = SessionApprovalStore(baseDirectory: dir)
            let t0 = Date().timeIntervalSince1970
            let g = try store.grant(sessionId: "default", appKey: "com.example.notes", ticketId: "t1", approvedBy: "op", holder: "remote:k:1", now: t0)
            try check(store.useGrant(sessionId: "default", appKey: "com.example.notes", holder: "remote:k:2", now: t0 + 1) == nil, "other AI session")
            try check(store.useGrant(sessionId: "default", appKey: "com.example.notes", holder: nil, now: t0 + 1) == nil, "no holder")
            try check(store.useGrant(sessionId: "default", appKey: "com.example.other", holder: "remote:k:1", now: t0 + 1) == nil, "other app")
            try check(store.useGrant(sessionId: "default", appKey: "com.example.notes", holder: "remote:k:1", now: t0 + 29 * 60) != nil, "within idle window")
            try check(store.useGrant(sessionId: "default", appKey: "com.example.notes", holder: "remote:k:1", now: t0 + 29 * 60 + 31 * 60) == nil, "idle 31 minutes")

            var late = g
            late.lastUsedAt = g.expiresAt - 1
            try check(late.isLive(now: g.expiresAt - 0.5))
            try check(!late.isLive(now: g.expiresAt + 1), "8 hour cap")
            try checkEqual(g.expiresAt - g.createdAt, 8 * 60 * 60)

            // A grant written by another Corridor process does not apply here.
            let foreign: [[String: Any]] = [[
                "grantId": "sap_x", "sessionId": "default", "appKey": "com.example.notes", "ticketId": "t2",
                "ownerPid": Int(getpid()), "ownerRunId": "another-run", "createdAt": t0, "lastUsedAt": t0,
                "expiresAt": t0 + 3600, "idleTimeout": 1800, "uses": 0, "status": "active"
            ]]
            let file = dir.appendingPathComponent(SessionApprovalStore.filename)
            try JSONSerialization.data(withJSONObject: foreign).write(to: file)
            _ = chmod(file.path, 0o600)
            try checkEqual(store.listAll().count, 1, "hand-written grant decodes")
            try check(store.useGrant(sessionId: "default", appKey: "com.example.notes", holder: nil, now: t0 + 1) == nil, "foreign run")
        }
    }

    runner.run("MCP approval_required tells the caller what one approval covers") {
        try withTempDir { dir in
            let (_, service, _) = try makeScopedService(in: dir, scope: .session)
            let emitter = try AuditEmitter(auditFileURL: dir.appendingPathComponent("audit.jsonl"))
            let engine = MCPServerEngine(service: service, auditEmitter: emitter)
            _ = try rpc(engine, ["jsonrpc": "2.0", "id": 1, "method": "initialize", "params": ["protocolVersion": "2025-06-18"]])
            _ = try rpc(engine, ["jsonrpc": "2.0", "method": "notifications/initialized"])
            let snap = try toolPayload(try rpc(engine, [
                "jsonrpc": "2.0", "id": 2, "method": "tools/call",
                "params": ["name": "desktop_snapshot", "arguments": ["app": "MockEditor", "max_elements": 5000]]
            ]))
            guard let saveRef = refIn(snap, identifier: "btn_save") else { throw TestFailure("no btn_save ref") }
            let turn1 = try toolPayload(try rpc(engine, [
                "jsonrpc": "2.0", "id": 3, "method": "tools/call",
                "params": ["name": "desktop_click", "arguments": ["ref": saveRef]]
            ]))
            try checkEqual(turn1["status"] as? String, "approval_required")
            try checkEqual(turn1["approval_scope"] as? String, "session")
            let note = turn1["scope_note"] as? String ?? ""
            try check(note.contains("approvals stop"), "scope note should say how to stop")
            try check(note.contains("Destructive shortcuts stay blocked"))
            guard let ticketId = turn1["ticketId"] as? String else { throw TestFailure("no ticket id") }
            _ = try service.approveTicket(ticketId: ticketId, approvedBy: "test_operator")
            let turn2 = try toolPayload(try rpc(engine, [
                "jsonrpc": "2.0", "id": 4, "method": "tools/call",
                "params": ["name": "desktop_click", "arguments": ["ref": saveRef, "approval_ticket": ticketId]]
            ]))
            try checkEqual(turn2["ok"] as? Bool, true)
            let turn3 = try toolPayload(try rpc(engine, [
                "jsonrpc": "2.0", "id": 5, "method": "tools/call",
                "params": ["name": "desktop_click", "arguments": ["ref": saveRef]]
            ]))
            try checkEqual(turn3["ok"] as? Bool, true, "second click runs without a new ticket")
        }
    }
}
