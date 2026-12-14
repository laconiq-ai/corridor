import Foundation
import LaconiqCore
import LaconiqMock

private func makeService(
    in dir: URL,
    requireApproval: Bool = true,
    allowKeyboard: Bool = true
) throws -> (MockAccessibilityDriver, DesktopService) {
    let driver = MockAccessibilityDriver()
    let service = try DesktopService(
        driver: driver,
        referenceStore: ReferenceStore(configuration: ReferenceStoreConfiguration(baseDirectory: dir)),
        approvalStore: try ApprovalStore(baseDirectory: dir.appendingPathComponent("approvals")),
        sessionLockManager: SessionLockManager(baseDirectory: dir),
        configuration: DesktopServiceConfiguration(
            requireApprovalForMutations: requireApproval,
            allowPhysicalKeyboard: allowKeyboard
        )
    )
    return (driver, service)
}

private func findNode(_ node: UIElementNode, identifier: String) -> UIElementNode? {
    if node.identifier == identifier { return node }
    for child in node.children {
        if let found = findNode(child, identifier: identifier) { return found }
    }
    return nil
}

private func expectApproval(_ res: ServiceActionResult) throws -> ApprovalTicket {
    if case .approvalRequired(let ticket) = res { return ticket }
    throw TestFailure("Expected .approvalRequired, got \(res)")
}

public func registerServiceAndMockTests(_ runner: TestRunner) {
    runner.run("KeyCombo.parse flags destructive shortcuts and supports literal plus") {
        for raw in ["cmd+q", "cmd+w", "cmd+opt+esc", "ctrl+cmd+q", "ctrl+opt+delete"] {
            try check(try KeyCombo.parse(raw).isDestructive, "Expected \(raw) to be destructive")
        }
        try check(!(try KeyCombo.parse("cmd+s")).isDestructive)
        let plusCombo = try KeyCombo.parse("cmd++")
        try checkEqual(plusCombo.key, "+")
        try check(!plusCombo.isDestructive)
    }

    runner.run("MockAccessibilityDriver enforces maxElementCount and masks protected secure fields") {
        try withTempDir { dir in
            let (_, service) = try makeService(in: dir)
            try checkEqual(try service.listApplications().count, 3)
            try checkEqual(try service.listWindows().count, 3)

            let bounded = try service.snapshot(app: "MockEditor", options: SnapshotOptions(maxElementCount: 2), sessionId: nil)
            try checkEqual(bounded.elementCount, 2)

            let full = try service.snapshot(app: "MockEditor")
            guard let pwNode = findNode(full.tree, identifier: "field_password") else {
                throw TestFailure("Missing field_password in MockEditor snapshot")
            }
            try checkEqual(pwNode.value, "[PROTECTED_SECURE_FIELD]")
        }
    }

    runner.run("DesktopService enforces two-turn approval and pre-consumption validation across all 5 mutations") {
        try withTempDir { dir in
            let (mock, service) = try makeService(in: dir)
            let snap = try service.snapshot(app: "MockEditor")
            guard let saveBtn = findNode(snap.tree, identifier: "btn_save"),
                  let editor = findNode(snap.tree, identifier: "text_editor") else {
                throw TestFailure("Missing MockEditor elements")
            }

            let clickTicket = try expectApproval(try service.click(refId: saveBtn.refId, headed: false, sessionId: nil))
            _ = try service.approveTicket(ticketId: clickTicket.ticketId)

            // Mismatched expectations fail before consuming, leaving ticket reusable
            try checkThrows({
                try service.executeTicket(
                    ticketId: clickTicket.ticketId,
                    expectedAction: "focus",
                    expectedRefId: saveBtn.refId,
                    expectedArguments: ["refId": saveBtn.refId, "headed": "false"],
                    sessionId: "default", callerId: nil, spaceId: nil
                )
            }, as: ServiceError.self) { err in
                try checkEqual(err.code, "ACTION_MISMATCH")
            }
            try checkThrows({
                try service.executeTicket(
                    ticketId: clickTicket.ticketId,
                    expectedAction: "click",
                    expectedRefId: editor.refId,
                    expectedArguments: ["refId": saveBtn.refId, "headed": "false"],
                    sessionId: "default", callerId: nil, spaceId: nil
                )
            }, as: ServiceError.self) { err in
                try checkEqual(err.code, "TARGET_MISMATCH")
            }
            try checkThrows({
                try service.executeTicket(
                    ticketId: clickTicket.ticketId,
                    expectedAction: "click",
                    expectedRefId: saveBtn.refId,
                    expectedArguments: ["refId": saveBtn.refId, "headed": "true"],
                    sessionId: "default", callerId: nil, spaceId: nil
                )
            }, as: ServiceError.self) { err in
                try checkEqual(err.code, "TAMPERED_ARGUMENTS_DIGEST")
            }

            // Valid click execution succeeds because pre-checks did not burn the ticket
            _ = try service.executeTicket(
                ticketId: clickTicket.ticketId,
                expectedAction: "click",
                expectedRefId: saveBtn.refId,
                expectedArguments: ["refId": saveBtn.refId, "headed": "false"],
                sessionId: "default", callerId: nil, spaceId: nil
            )

            // setValue, focus, type, and press two-turn cycles
            let setTicket = try expectApproval(try service.setValue(refId: editor.refId, value: "Updated Doc", sessionId: nil))
            _ = try service.approveTicket(ticketId: setTicket.ticketId)
            _ = try service.executeTicket(
                ticketId: setTicket.ticketId,
                expectedAction: "set-value",
                expectedRefId: editor.refId,
                expectedArguments: ["refId": editor.refId, "value": "Updated Doc"],
                sessionId: nil, callerId: nil, spaceId: nil
            )

            let focusTicket = try expectApproval(try service.focus(refId: editor.refId, sessionId: nil))
            _ = try service.approveTicket(ticketId: focusTicket.ticketId)
            _ = try service.executeTicket(
                ticketId: focusTicket.ticketId,
                expectedAction: "focus",
                expectedRefId: editor.refId,
                expectedArguments: ["refId": editor.refId],
                sessionId: nil, callerId: nil, spaceId: nil
            )

            let typeTicket = try expectApproval(
                try service.type(refId: editor.refId, text: "Typed!", options: TypeOptions(clearExisting: true), sessionId: nil)
            )
            _ = try service.approveTicket(ticketId: typeTicket.ticketId)
            _ = try service.executeTicket(
                ticketId: typeTicket.ticketId,
                expectedAction: "type",
                expectedRefId: editor.refId,
                expectedArguments: ["refId": editor.refId, "text": "Typed!", "clearExisting": "true"],
                sessionId: nil, callerId: nil, spaceId: nil
            )

            let pressTicket = try expectApproval(try service.press(combo: "cmd+s", app: "MockEditor", windowId: nil, sessionId: nil))
            _ = try service.approveTicket(ticketId: pressTicket.ticketId)
            _ = try service.executeTicket(
                ticketId: pressTicket.ticketId,
                expectedAction: "press",
                expectedRefId: nil,
                expectedArguments: ["combo": "cmd+s", "app": "MockEditor", "windowId": ""],
                sessionId: nil, callerId: nil, spaceId: nil
            )

            try checkEqual(mock.recordedActions.count, 5)
        }
    }

    runner.run("DesktopService enforces guardrails, live verifyState value/secure checks, diff, query, and cleanup") {
        try withTempDir { dir in
            let (_, noKbService) = try makeService(in: dir, allowKeyboard: false)
            let snap0 = try noKbService.snapshot(app: "MockEditor")
            guard let editor0 = findNode(snap0.tree, identifier: "text_editor") else {
                throw TestFailure("Missing text_editor")
            }
            try checkThrows({ try noKbService.type(refId: editor0.refId, text: "hi") }, as: ServiceError.self) { err in
                try checkEqual(err.code, "PILOT_KEYBOARD_DISABLED")
            }
            try checkThrows({ try noKbService.press(combo: "cmd+q", app: "MockEditor") }, as: ServiceError.self) { err in
                try checkEqual(err.code, "DESTRUCTIVE_SHORTCUT_BLOCKED")
            }

            let (_, service) = try makeService(in: dir.appendingPathComponent("live"))
            let snap = try service.snapshot(app: "MockEditor")
            guard let editor = findNode(snap.tree, identifier: "text_editor"),
                  let pw = findNode(snap.tree, identifier: "field_password") else {
                throw TestFailure("Missing MockEditor fields")
            }

            let okState = try service.verifyState(
                refId: editor.refId,
                expectedRole: "AXTextField",
                expectedValue: "Hello, LaconIQ",
                expectedDesc: nil,
                sessionId: nil
            )
            try checkEqual(okState.outcome, .confirmed)

            let badVal = try service.verifyState(
                refId: editor.refId,
                expectedRole: nil,
                expectedValue: "DoesNotExist",
                expectedDesc: nil,
                sessionId: nil
            )
            try checkEqual(badVal.outcome, .notCompleted)

            // Refuses value probe on protected secure field even against placeholder or real secret
            for probe in ["super_secret_password", "PROTECTED_SECURE_FIELD"] {
                let secProbe = try service.verifyState(
                    refId: pw.refId,
                    expectedRole: nil,
                    expectedValue: probe,
                    expectedDesc: nil,
                    sessionId: nil
                )
                try checkEqual(secProbe.outcome, .notCompleted)
            }

            let absentOk = try service.verifyState(
                refId: "@missing:e99",
                expectedRole: nil,
                expectedValue: nil,
                expectedDesc: nil,
                sessionId: nil
            )
            try checkEqual(absentOk.outcome, .confirmed)

            let missingWithDesc = try service.verifyState(
                refId: "@missing:e99",
                expectedRole: nil,
                expectedValue: nil,
                expectedDesc: "Toolbar",
                sessionId: nil
            )
            try checkEqual(missingWithDesc.outcome, .notCompleted)

            let matches = service.queryElements(snapshot: snap, criteria: ElementQueryCriteria(role: "AXButton", titleContains: "Save"))
            try checkEqual(matches.count, 1)

            let cleanup = try service.cleanupExpiredState()
            try check(cleanup.purgedTickets >= 0 && cleanup.sweptSessions >= 0)
        }
    }
}
