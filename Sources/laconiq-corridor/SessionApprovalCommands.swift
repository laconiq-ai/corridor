import Foundation
import LaconiqCore

/// Human-only CLI for session approvals:
///   corridor approvals [list [--all]]
///   corridor approvals stop [<grantId> | --all]
///   corridor approvals mode [session | per-action]
enum SessionApprovalCommands {
    static let subcommand = "approvals"

    static func execute(arguments: [String], store: SessionApprovalStore = SessionApprovalStore()) throws -> Int32 {
        if arguments.contains("--help") || arguments.contains("-h") {
            printHelp()
            return 0
        }
        let positional = positionals(after: subcommand, in: arguments)
        let action = positional.first ?? "list"
        switch action {
        case "list":
            let showAll = arguments.contains("--all")
            let now = Date().timeIntervalSince1970
            let grants = showAll ? store.listAll() : store.listActive(now: now)
            let items: [[String: Any]] = grants.map { g in
                var item: [String: Any] = [
                    "grantId": g.grantId,
                    "sessionId": g.sessionId,
                    "app": g.appKey,
                    "ticketId": g.ticketId,
                    "createdAt": g.createdAt,
                    "lastUsedAt": g.lastUsedAt,
                    "expiresAt": g.expiresAt,
                    "idleTimeoutSeconds": g.idleTimeout,
                    "uses": g.uses,
                    "status": g.isActiveForListing(now: now) ? "active" : (g.status == "stopped" ? "stopped" : "ended")
                ]
                if let by = g.approvedBy { item["approvedBy"] = by }
                return item
            }
            writeJSON([
                "ok": true,
                "command": "approvals list",
                "data": [
                    "mode": ApprovalScope.resolvedDefault().rawValue,
                    "approvals": items
                ] as [String: Any]
            ])
            return 0
        case "stop":
            let target = positional.dropFirst().first
            if target == nil && !arguments.contains("--all") {
                writeJSON([
                    "ok": false,
                    "error": [
                        "code": "MISSING_TARGET",
                        "message": "Say which approval to stop, or use --all. Next: run 'corridor approvals list' to see them."
                    ]
                ])
                return 2
            }
            let stopped = try store.stop(grantId: target, by: "local_operator")
            writeJSON([
                "ok": true,
                "command": "approvals stop",
                "data": ["stopped": stopped] as [String: Any]
            ])
            return 0
        case "mode":
            if let raw = positional.dropFirst().first {
                guard let scope = ApprovalScope.parse(raw) else {
                    writeJSON([
                        "ok": false,
                        "error": [
                            "code": "INVALID_MODE",
                            "message": "Mode must be 'session' or 'per-action'."
                        ]
                    ])
                    return 2
                }
                try ApprovalScope.saveSetting(scope)
                if scope == .perAction {
                    _ = try store.stop(grantId: nil, by: "mode_change")
                }
                writeJSON([
                    "ok": true,
                    "command": "approvals mode",
                    "data": [
                        "mode": scope.rawValue,
                        "note": "Applies to Corridor processes started from now on. Restart Corridor so a running one uses it."
                    ] as [String: Any]
                ])
                return 0
            }
            writeJSON([
                "ok": true,
                "command": "approvals mode",
                "data": ["mode": ApprovalScope.resolvedDefault().rawValue] as [String: Any]
            ])
            return 0
        default:
            printHelp()
            return 2
        }
    }

    private static func positionals(after sub: String, in arguments: [String]) -> [String] {
        guard let idx = arguments.firstIndex(of: sub) else { return [] }
        return arguments[(idx + 1)...].filter { !$0.hasPrefix("-") }
    }

    private static func printHelp() {
        let msg = """
        Usage:
          corridor approvals [list [--all]]
          corridor approvals stop <grantId> | --all
          corridor approvals mode [session | per-action]

        By default one approval lets the same AI session keep acting in the same app
        until it is idle for 30 minutes, 8 hours pass, Corridor restarts, or you stop it.
        Password fields and broad-reach apps (terminals, code editors, Finder, System
        Settings, password managers) ask every time. 'per-action' asks for every action.
        Destructive shortcuts stay blocked in every mode.
        """
        FileHandle.standardOutput.write(Data((msg + "\n").utf8))
    }

    private static func writeJSON(_ dict: [String: Any]) {
        if let data = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]) {
            FileHandle.standardOutput.write(data)
            FileHandle.standardOutput.write(Data("\n".utf8))
        }
    }
}
