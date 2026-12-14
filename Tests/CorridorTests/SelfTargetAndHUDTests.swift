import Foundation
import LaconiqCore
import LaconiqMock
#if os(macOS)
import LaconiqMacOSHUD
#endif

public enum V1CharacterizationPins {
    public static let expectedToolNames: [String] = [
        "desktop_status",
        "desktop_permissions",
        "desktop_list_apps",
        "desktop_list_windows",
        "desktop_snapshot",
        "desktop_click",
        "desktop_type",
        "desktop_set_value",
        "desktop_press",
        "desktop_focus",
        "desktop_reject_ticket",
        "desktop_get_ticket",
        "desktop_diff_snapshots",
        "desktop_find_elements",
        "desktop_verify_state",
        "desktop_session_status",
        "desktop_human_takeover"
    ]
}

public func registerSelfTargetAndHUDTests(_ runner: TestRunner) {
    runner.run("SelfTargetGuard blocks current PID and com.laconiq.corridor across apps and locators") {
        let selfPid = ProcessInfo.processInfo.processIdentifier
        try checkThrows({
            try SelfTargetGuard.assertNotSelfTarget(pid: selfPid, bundleId: "com.example.other")
        }, as: RemoteError.self) { err in
            try checkEqual(err.code, .selfTargetForbidden)
        }

        let selfApp = ResolvedApp(
            pid: 99_999,
            name: "LaconIQ Corridor",
            bundleId: "com.laconiq.corridor",
            processStartTime: 100.0
        )
        try checkThrows({
            try SelfTargetGuard.assertNotSelfTarget(app: selfApp)
        }, as: RemoteError.self) { err in
            try checkEqual(err.code, .selfTargetForbidden)
        }

        let normalApp = ResolvedApp(
            pid: 1001,
            name: "MockEditor",
            bundleId: "com.laconiq.mock.editor",
            processStartTime: 100.0
        )
        try SelfTargetGuard.assertNotSelfTarget(app: normalApp)
    }

    #if os(macOS)
    runner.run("ApprovalHUDGate enforces keyboard disablement, physical HID source check, and 600ms arming delay") {
        let kb = ApprovalHUDGate.shouldAcceptApprovalInput(
            presentedAt: 10.0,
            eventTimestamp: 11.0,
            isKeyboardTrigger: true,
            isPhysicalHIDSource: true
        )
        try check(!kb.accepted)

        let synthetic = ApprovalHUDGate.shouldAcceptApprovalInput(
            presentedAt: 10.0,
            eventTimestamp: 11.0,
            isKeyboardTrigger: false,
            isPhysicalHIDSource: false
        )
        try check(!synthetic.accepted)

        let earlyClick = ApprovalHUDGate.shouldAcceptApprovalInput(
            presentedAt: 10.0,
            eventTimestamp: 10.300,
            isKeyboardTrigger: false,
            isPhysicalHIDSource: true
        )
        try check(!earlyClick.accepted)

        let armedPhysicalClick = ApprovalHUDGate.shouldAcceptApprovalInput(
            presentedAt: 10.0,
            eventTimestamp: 10.650,
            isKeyboardTrigger: false,
            isPhysicalHIDSource: true
        )
        try check(armedPhysicalClick.accepted)
        try check(armedPhysicalClick.rejectionReason == nil)
    }
    #endif

    runner.run("v1.0.0 Characterization Pins preserve 17 MCP tools, self-approval ban, and 900s ticket TTL") {
        let actualNames = ToolRegistry.allTools.map { $0.name }
        try checkEqual(actualNames.count, 17)
        try checkEqual(actualNames, V1CharacterizationPins.expectedToolNames)
        try checkEqual(CorridorIdentity.expiryWindow, 900.0)

        try withTempDir { dir in
            let mock = MockAccessibilityDriver()
            let service = try DesktopService(
                driver: mock,
                referenceStore: ReferenceStore(configuration: ReferenceStoreConfiguration(baseDirectory: dir)),
                approvalStore: try ApprovalStore(baseDirectory: dir.appendingPathComponent("approvals")),
                sessionLockManager: SessionLockManager(baseDirectory: dir)
            )
            let engine = MCPServerEngine(service: service)
            _ = engine.processMessage(data: try JSONSerialization.data(withJSONObject: [
                "jsonrpc": "2.0", "id": 1, "method": "initialize",
                "params": ["protocolVersion": "2024-11-05", "capabilities": [:], "clientInfo": ["name": "pin", "version": "1.0"]]
            ]))
            let selfApproveData = engine.processMessage(data: try JSONSerialization.data(withJSONObject: [
                "jsonrpc": "2.0", "id": 2, "method": "tools/call",
                "params": ["name": "desktop_approve_ticket", "arguments": ["ticket_id": "t_1"]]
            ]))!
            let selfApproveText = String(decoding: selfApproveData, as: UTF8.self)
            try check(selfApproveText.contains("UNSUPPORTED_OPERATION"))
        }
    }
}
