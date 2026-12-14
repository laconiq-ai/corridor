import Foundation
import LaconiqCore
import LaconiqCommander
import LaconiqMock
#if os(macOS)
import LaconiqMacOS
import LaconiqMacOSHUD
#endif

enum LocalCommands {
    static let localSubcommands: Set<String> = [
        "handover", "setup-agents", "up", "quickstart", "down", "permissions", "memory", "approvals"
    ]

    static let valuedFlags: Set<String> = [
        "--session", "-s", "--format", "-f", "--profile", "--allow-root", "--allow-tools",
        "--interaction-mode", "--allow-app", "--app", "--window", "--reason",
        "--operator",
        "--revoke", "--ttl",
        "--client", "--home", "--command-path",
        "--workspace", "--config-dir", "--scope", "--target", "--arg-prefix", "--id", "--key", "--value", "--tag"
    ]

    private static let permissionsGovernanceActions: Set<String> = ["list", "grant", "revoke", "revoke-all"]
    private static let permissionsGovernanceFlags: Set<String> = [
        "--all", "--config-dir", "--scope", "--target", "--ttl", "--arg-prefix", "--id"
    ]

    static func isOSAccessibilityPermissionsCheck(_ args: [String]) -> Bool {
        if args.contains("--help") || args.contains("-h") { return false }
        if args.contains("--prompt") { return true }
        for arg in args.dropFirst() where arg != "permissions" {
            if permissionsGovernanceActions.contains(arg) || permissionsGovernanceFlags.contains(arg) {
                return false
            }
        }
        return true
    }

    static func firstSubcommand(in args: [String]) -> String? {
        var idx = 1
        while idx < args.count {
            let arg = args[idx]
            if valuedFlags.contains(arg) {
                idx += 2
                continue
            }
            if arg.hasPrefix("-") {
                idx += 1
                continue
            }
            return arg
        }
        return nil
    }

    static func isApprovalHUDRequested(arguments: [String]) -> Bool {
        if arguments.contains("--approval-hud") { return true }
        if ProcessInfo.processInfo.environment["CORRIDOR_APPROVAL_HUD"] == "1" { return true }
        return false
    }

    #if os(macOS)
    static func attachLiveApprovalHUDIfRequested(
        arguments: [String],
        isMock: Bool,
        approvalStore: ApprovalStore,
        operatorLabel: String?
    ) -> ApprovalHUDController? {
        guard !isMock, isApprovalHUDRequested(arguments: arguments) else { return nil }
        let hud = ApprovalHUDController()
        approvalStore.setOnTicketCreated { [approvalStore] ticket in
            hud.presentApprovalPrompt(ticket: ticket, operatorLabel: operatorLabel) { approved, actor, reason in
                if approved {
                    _ = try? approvalStore.approveTicket(ticketId: ticket.ticketId, approvedBy: actor)
                } else {
                    _ = try? approvalStore.rejectTicket(ticketId: ticket.ticketId, rejectedBy: actor, reason: reason)
                }
            }
        }
        return hud
    }
    #endif

    static func maybeExecute(
        arguments: [String],
        driver: PlatformAccessibilityDriver,
        isMock: Bool
    ) -> Int32? {
        guard let sub = firstSubcommand(in: arguments), localSubcommands.contains(sub) else {
            return nil
        }
        if sub == "permissions" && isOSAccessibilityPermissionsCheck(arguments) {
            return nil
        }

        if arguments.contains("--help") || arguments.contains("-h") {
            if GovernanceCommands.subcommands.contains(sub) {
                return (try? GovernanceCommands.execute(subcommand: sub, arguments: arguments)) ?? 0
            }
            if sub == SessionApprovalCommands.subcommand {
                return (try? SessionApprovalCommands.execute(arguments: arguments)) ?? 0
            }
            CorridorUpCommand.printSubcommandHelp(sub)
            return 0
        }


        do {
            switch sub {
            case "handover":
                return try runHandover(arguments: arguments)
            case "setup-agents":
                return try AgentIntegrationCommands.runSetupAgents(arguments: arguments)
            case "up", "quickstart":
                return try AgentIntegrationCommands.runUp(arguments: arguments)
            case "down":
                return try CorridorUpCommand.runDown(arguments: arguments)
            case "permissions", "memory":
                return try GovernanceCommands.execute(subcommand: sub, arguments: arguments)
            case "approvals":
                return try SessionApprovalCommands.execute(arguments: arguments)
            default:
                return nil
            }
        } catch let pErr as PermissionGrantError {
            writeJSONError(code: pErr.code.rawValue, message: pErr.reason)
            return 78
        } catch let mErr as WorkspaceMemoryError {
            writeJSONError(code: mErr.code.rawValue, message: mErr.reason)
            return 78
        } catch let sErr as ServiceError {
            writeJSONError(code: sErr.code, message: sErr.localizedDescription)
            return sErr.exitCode
        } catch let cmdErr as CommanderError {
            writeJSONError(code: cmdErr.code.rawValue, message: cmdErr.reason)
            return cmdErr.cliExitCode
        } catch {
            writeJSONError(code: "INTERNAL_ERROR", message: error.localizedDescription)
            return 1
        }
    }

    private static func runHandover(arguments: [String]) throws -> Int32 {
        let session = flagValue("--session", in: arguments) ?? flagValue("-s", in: arguments) ?? "default"
        let store = HandoverConsentStore()

        if arguments.contains("--revoke-grant") || arguments.contains("--revoke-handover") || (arguments.contains("--revoke") && flagValue("--revoke", in: arguments) == nil) {
            let reason = flagValue("--reason", in: arguments) ?? "Revoked by operator via corridor handover."
            let revoked = try store.revoke(sessionId: session, reason: reason)
            writeJSON([
                "ok": true,
                "command": "handover",
                "action": "revoke",
                "sessionId": session,
                "revoked": revoked != nil
            ])
            return 0
        }

        if let revokeSession = flagValue("--revoke", in: arguments) {
            let targetSess = revokeSession.hasPrefix("-") ? session : revokeSession
            let reason = flagValue("--reason", in: arguments) ?? "Revoked by operator via corridor handover."
            let revoked = try store.revoke(sessionId: targetSess, reason: reason)
            writeJSON([
                "ok": true,
                "command": "handover",
                "action": "revoke",
                "sessionId": targetSess,
                "revoked": revoked != nil
            ])
            return 0
        }

        if arguments.contains("--grant") {
            guard let app = flagValue("--app", in: arguments) else {
                writeJSONError(
                    code: "MISSING_ARGUMENT",
                    message: "Usage: corridor handover --grant --app <name|bundleId|pid> [--window <windowId>] [--ttl <seconds>] [--session <id>]"
                )
                return 2
            }
            let winId = flagValue("--window", in: arguments)
            let ttl = flagValue("--ttl", in: arguments).flatMap(Double.init) ?? HandoverConsentStore.defaultTTL
            let operatorId = flagValue("--operator", in: arguments) ?? "local_operator"
            let grant = try store.grant(
                sessionId: session,
                allowedApp: app,
                allowedWindowId: winId,
                ttl: ttl,
                grantedBy: operatorId
            )
            // Also clear any prior handover_guard takeover lock on this session when operator explicitly re-grants handover.
            let lockMgr = SessionLockManager(baseDirectory: store.baseDirectory)
            if (try? lockMgr.getStatus(sessionId: session).controlState) == .humanTakeover {
                _ = try? lockMgr.releaseTakeover(sessionId: session, checkpoint: "handover_regranted")
            }
            writeJSON([
                "ok": true,
                "command": "handover",
                "action": "grant",
                "grantId": grant.grantId,
                "sessionId": grant.sessionId,
                "allowedApp": grant.allowedApp,
                "allowedWindowId": grant.allowedWindowId ?? "",
                "expiresAt": grant.expiresAt,
                "status": grant.status
            ])
            return 0
        }

        // Default or --status: inspect current handover grant
        if let grant = store.currentGrant(sessionId: session) {
            writeJSON([
                "ok": true,
                "command": "handover",
                "active": grant.isActive,
                "grantId": grant.grantId,
                "sessionId": grant.sessionId,
                "allowedApp": grant.allowedApp,
                "allowedWindowId": grant.allowedWindowId ?? "",
                "expiresAt": grant.expiresAt,
                "status": grant.isExpired && grant.status == "active" ? "expired" : grant.status,
                "interruptionReason": grant.interruptionReason ?? ""
            ])
        } else {
            writeJSON([
                "ok": true,
                "command": "handover",
                "active": false,
                "sessionId": session,
                "status": "none"
            ])
        }
        return 0
    }


    private static func positionalAfter(_ subcommand: String, in args: [String]) -> String? {
        guard let subIdx = args.firstIndex(of: subcommand) else { return nil }
        var idx = subIdx + 1
        while idx < args.count {
            let arg = args[idx]
            if arg.hasPrefix("--") {
                idx += 2
                continue
            }
            return arg
        }
        return nil
    }

    private static func flagValue(_ flag: String, in args: [String]) -> String? {
        guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
        let val = args[idx + 1]
        if val.hasPrefix("-") { return nil }
        return val
    }

    private static func flagValues(_ flag: String, in args: [String]) -> [String] {
        var values: [String] = []
        var idx = 0
        while idx < args.count {
            if args[idx] == flag && idx + 1 < args.count && !args[idx + 1].hasPrefix("-") {
                values.append(args[idx + 1])
                idx += 2
            } else {
                idx += 1
            }
        }
        return values
    }

    private static func writeJSON(_ dict: [String: Any]) {
        if let data = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]) {
            FileHandle.standardOutput.write(data)
            FileHandle.standardOutput.write(Data("\n".utf8))
        }
    }

    private static func writeJSONError(code: String, message: String) {
        if let data = try? JSONSerialization.data(
            withJSONObject: ["ok": false, "error_code": code, "message": message],
            options: [.prettyPrinted, .sortedKeys]
        ) {
            FileHandle.standardError.write(data)
            FileHandle.standardError.write(Data("\n".utf8))
        }
    }

}
