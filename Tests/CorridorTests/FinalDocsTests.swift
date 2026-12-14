import Foundation
import LaconiqCore
import LaconiqMock

// Final docs round (review notes on a00b8acd): `corridor --help` must list up and down, and the help and
// MCP instructions must state the approval boundary honestly. Uses only API present at a00b8acd.

func registerFinalDocsTests(_ runner: TestRunner) {
    runner.run("FINAL N3/N4: --help lists up and down, and help and MCP instructions state the approval boundary") {
        let bin = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("laconiq-corridor").path
        try check(FileManager.default.isExecutableFile(atPath: bin), "laconiq-corridor binary not built at \(bin)")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: bin)
        p.arguments = ["--help"]
        let outP = Pipe(), errP = Pipe()
        p.standardOutput = outP; p.standardError = errP
        try p.run()
        let help = String(decoding: outP.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            + String(decoding: errP.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        try checkEqual(p.terminationStatus, 0)
        let lines = help.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        for cmd in ["up ", "down ", "permissions list", "memory list", "version "] {
            try check(lines.contains { $0.hasPrefix(cmd) }, "--help must list '\(cmd.trimmingCharacters(in: .whitespaces))'")
        }
        try check(!help.contains("cannot approve its own tickets"), "help must not claim the process cannot approve its own tickets")
        try check(help.contains("MCP tools cannot approve tickets"), "help must state that MCP tools cannot approve tickets")

        try withTempDir { dir in
            let service = try DesktopService(
                driver: MockAccessibilityDriver(),
                referenceStore: ReferenceStore(configuration: ReferenceStoreConfiguration(baseDirectory: dir)),
                approvalStore: try ApprovalStore(baseDirectory: dir.appendingPathComponent("approvals")),
                sessionLockManager: SessionLockManager(baseDirectory: dir)
            )
            let engine = MCPServerEngine(service: service)
            let req: [String: Any] = ["jsonrpc": "2.0", "id": 1, "method": "initialize", "params": ["protocolVersion": "2025-06-18"]]
            let resp = engine.processMessage(data: try JSONSerialization.data(withJSONObject: req))!
            let obj = try JSONSerialization.jsonObject(with: resp) as? [String: Any]
            let instructions = ((obj?["result"] as? [String: Any])?["instructions"] as? String) ?? ""
            try check(instructions.contains("MCP tools cannot approve tickets"), "instructions must state that MCP tools cannot approve tickets")
            try check(instructions.contains("shell access"), "instructions must say shell access as the user can approve")
            try check(!instructions.contains("cannot approve its own tickets"), "instructions must not claim the server cannot approve its own tickets")
        }
    }
}
