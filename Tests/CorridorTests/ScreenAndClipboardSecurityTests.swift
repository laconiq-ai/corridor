import Foundation
import LaconiqCore
import LaconiqMock
import LaconiqCommander
#if os(macOS)
import LaconiqMacOS
#endif

public func registerScreenAndClipboardSecurityTests(_ runner: TestRunner) {
    #if os(macOS)
    runner.run("SensitiveWindowGuard and ClipboardPasteboardGuard block Keychain, 1Password, Secure Input, and concealed pasteboard types") {
        try checkThrows({
            try SensitiveWindowGuard.assertCaptureSafe(bundleId: "com.laconiq.corridor", ownerName: nil, secureInputActive: false)
        }, as: CommanderError.self) { try checkEqual($0.code, .screenshotSensitiveWindow) }

        try checkThrows({
            try SensitiveWindowGuard.assertCaptureSafe(bundleId: "com.apple.keychainaccess", ownerName: nil, secureInputActive: false)
        }, as: CommanderError.self) { try checkEqual($0.code, .screenshotSensitiveWindow) }

        try checkThrows({
            try SensitiveWindowGuard.assertCaptureSafe(bundleId: "com.1password.1password", ownerName: nil, secureInputActive: false)
        }, as: CommanderError.self) { try checkEqual($0.code, .screenshotSensitiveWindow) }

        try checkThrows({
            try SensitiveWindowGuard.assertCaptureSafe(bundleId: "com.apple.TextEdit", ownerName: "TextEdit", secureInputActive: true)
        }, as: CommanderError.self) { try checkEqual($0.code, .screenshotSensitiveWindow) }

        try SensitiveWindowGuard.assertCaptureSafe(bundleId: "com.apple.TextEdit", ownerName: "TextEdit", secureInputActive: false)

        for concealed in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "com.agilebits.onepassword"] {
            try checkThrows({
                try ClipboardPasteboardGuard.assertTypesSafe(["public.utf8-plain-text", concealed])
            }, as: CommanderError.self) { try checkEqual($0.code, .clipboardConcealedData) }
        }

        let oversized = String(repeating: "x", count: 65_537)
        try checkThrows({
            try ClipboardPasteboardGuard.assertPayloadSize(oversized)
        }, as: CommanderError.self) { try checkEqual($0.code, .resourceCapExceeded) }

        // QA-08 regression guard: MacOSCommanderDriver.parseWindowID must accept live hyphenated IDs ("w-42190") as well as underscore IDs ("win_1")
        try checkEqual(try MacOSCommanderDriver.parseWindowID("w-42190").1, 42190)
        try checkEqual(try MacOSCommanderDriver.parseWindowID("win-42190").1, 42190)
        try checkEqual(try MacOSCommanderDriver.parseWindowID("w_42190").1, 42190)
        try checkEqual(try MacOSCommanderDriver.parseWindowID("win_42190").1, 42190)

        // Finding 6 privacy guard: validateDisplayTarget & captureScreenshot must fail closed on missing window_id / display_id without falling back to displays.first
        try checkThrows({
            _ = try MacOSCommanderDriver.validateDisplayTarget(requestedDisplayId: 999_999_999, activeDisplays: [1, 2])
        }, as: ServiceError.self) { err in
            try checkEqual(err.code, "INVALID_PARAMETER")
            try check(err.localizedDescription.contains("DISPLAY_NOT_FOUND"))
        }

        try checkThrows({
            _ = try MacOSCommanderDriver.validateDisplayTarget(requestedDisplayId: 0, activeDisplays: [1, 2])
        }, as: ServiceError.self) { err in
            try checkEqual(err.code, "INVALID_PARAMETER")
        }

        try checkEqual(try MacOSCommanderDriver.validateDisplayTarget(requestedDisplayId: 2, activeDisplays: [1, 2]), 2)

        try checkThrows({
            _ = try MacOSCommanderDriver.shared.captureScreenshot(
                request: ScreenshotCaptureRequest(scope: .display, displayId: 999_999_999)
            )
        }, as: ServiceError.self) { err in
            try check(err.localizedDescription.contains("DISPLAY_NOT_FOUND"))
        }
    }
    #endif

    runner.run("MCPServerEngine keeps 17 tools by default and exposes 31 gated tools under --profile commander") {
        try withTempDir { dir in
            let ws = dir.appendingPathComponent("workspace", isDirectory: true)
            try FileManager.default.createDirectory(at: ws, withIntermediateDirectories: true)
            try Data("hello commander\n".utf8).write(to: ws.appendingPathComponent("readme.txt"))

            let mockUI = MockAccessibilityDriver()
            let mockCmd = MockCommanderDriver()
            let approvalStore = try ApprovalStore(baseDirectory: dir.appendingPathComponent("approvals"))
            let service = try DesktopService(
                driver: mockUI,
                referenceStore: ReferenceStore(configuration: ReferenceStoreConfiguration(baseDirectory: dir)),
                approvalStore: approvalStore,
                sessionLockManager: SessionLockManager(baseDirectory: dir)
            )

            // 1. Default accessibility engine: 17 tools, fs_read rejected with ERR_PROFILE_TOOL_DISABLED
            let defaultEngine = MCPServerEngine(service: service)
            _ = defaultEngine.processMessage(data: try JSONSerialization.data(withJSONObject: [
                "jsonrpc": "2.0", "id": 1, "method": "initialize",
                "params": ["protocolVersion": "2025-06-18", "capabilities": [:], "clientInfo": ["name": "t", "version": "1"]]
            ]))
            let defListData = defaultEngine.processMessage(data: try JSONSerialization.data(withJSONObject: [
                "jsonrpc": "2.0", "id": 2, "method": "tools/list"
            ]))!
            let defList = try JSONSerialization.jsonObject(with: defListData) as? [String: Any]
            let defTools = (defList?["result"] as? [String: Any])?["tools"] as? [[String: Any]]
            try checkEqual(defTools?.count, 17)

            let disabledCallData = defaultEngine.processMessage(data: try JSONSerialization.data(withJSONObject: [
                "jsonrpc": "2.0", "id": 3, "method": "tools/call",
                "params": ["name": "fs_read", "arguments": ["path": "readme.txt"]]
            ]))!
            try check(String(decoding: disabledCallData, as: UTF8.self).contains("ERR_PROFILE_TOOL_DISABLED"))

            // 2. Opt-in commander engine: 17 + 14 = 31 tools, jailed fs_read + ticketed clipboard & screenshot
            let pack = try CommanderMCPToolPack(
                config: CommanderProfileConfig(allowRoots: [ws.path]),
                commanderDriver: mockCmd,
                approvalStore: approvalStore
            )
            let cmdEngine = MCPServerEngine(service: service, extensionPack: pack)
            _ = cmdEngine.processMessage(data: try JSONSerialization.data(withJSONObject: [
                "jsonrpc": "2.0", "id": 1, "method": "initialize",
                "params": ["protocolVersion": "2025-06-18", "capabilities": [:], "clientInfo": ["name": "t", "version": "1"]]
            ]))
            let cmdListData = cmdEngine.processMessage(data: try JSONSerialization.data(withJSONObject: [
                "jsonrpc": "2.0", "id": 2, "method": "tools/list"
            ]))!
            let cmdList = try JSONSerialization.jsonObject(with: cmdListData) as? [String: Any]
            let cmdTools = (cmdList?["result"] as? [String: Any])?["tools"] as? [[String: Any]]
            try checkEqual(cmdTools?.count, 31)

            // fs_read succeeds inside jail
            let readResp = cmdEngine.processMessage(data: try JSONSerialization.data(withJSONObject: [
                "jsonrpc": "2.0", "id": 3, "method": "tools/call",
                "params": ["name": "fs_read", "arguments": ["path": "readme.txt"]]
            ]))!
            try check(String(decoding: readResp, as: UTF8.self).contains("hello commander"))

            // window screenshot succeeds without ticket; display screenshot requires ticket
            let winShot = cmdEngine.processMessage(data: try JSONSerialization.data(withJSONObject: [
                "jsonrpc": "2.0", "id": 4, "method": "tools/call",
                "params": ["name": "desktop_screenshot", "arguments": ["scope": "window", "window_id": "win_1"]]
            ]))!
            try check(String(decoding: winShot, as: UTF8.self).contains("pngBase64"))

            let dispShot = cmdEngine.processMessage(data: try JSONSerialization.data(withJSONObject: [
                "jsonrpc": "2.0", "id": 5, "method": "tools/call",
                "params": ["name": "desktop_screenshot", "arguments": ["scope": "display"]]
            ]))!
            try check(String(decoding: dispShot, as: UTF8.self).contains("ERR_APPROVAL_REQUIRED"))

            // Concealed clipboard refused even after ticket approval
            mockCmd.simulatedConcealedClipboard = true
            let clipTurn1 = try pack.dispatchTool(toolName: "desktop_clipboard_read", args: ["nonce": "n1"])
            guard let clipTicketId = clipTurn1["ticket_id"] as? String else {
                throw TestFailure("Expected ticket_id for clipboard read")
            }
            _ = try approvalStore.approveTicket(ticketId: clipTicketId, approvedBy: "tester")
            try checkThrows({
                try pack.dispatchTool(toolName: "desktop_clipboard_read", args: ["nonce": "n1", "approval_ticket": clipTicketId])
            }, as: CommanderError.self) { err in
                try checkEqual(err.code, .clipboardConcealedData)
            }

            // Missing window_id / display_id and negative display_id fail closed without fallback or integer trap
            mockCmd.knownWindowIds = ["win_1"]
            mockCmd.knownDisplayIds = [1]
            try checkThrows({
                _ = try pack.dispatchTool(toolName: "desktop_screenshot", args: ["scope": "window", "window_id": "win_999"])
            }, as: ServiceError.self) { err in
                try checkEqual(err.code, "WINDOW_NOT_FOUND")
            }
            try checkThrows({
                _ = try pack.dispatchTool(toolName: "desktop_screenshot", args: ["scope": "display", "display_id": -1])
            }, as: ServiceError.self) { err in
                try checkEqual(err.code, "INVALID_PARAMETER")
            }
            let dispTicketTurn1 = try pack.dispatchTool(
                toolName: "desktop_screenshot",
                args: ["scope": "display", "display_id": 99]
            )
            guard let dispTicketId = dispTicketTurn1["ticket_id"] as? String else {
                throw TestFailure("Expected ticket_id for display_id=99")
            }
            _ = try approvalStore.approveTicket(ticketId: dispTicketId, approvedBy: "tester")
            try checkThrows({
                _ = try pack.dispatchTool(
                    toolName: "desktop_screenshot",
                    args: ["scope": "display", "display_id": 99, "approval_ticket": dispTicketId]
                )
            }, as: ServiceError.self) { err in
                try check(err.localizedDescription.contains("DISPLAY_NOT_FOUND"))
            }
        }
    }
}
