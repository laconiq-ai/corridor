import Foundation
import LaconiqCore
import LaconiqCommander

/// Human-only CLI subcommands for v1.3 Signed Permission Grants (`permissions`)
/// and non-authoritative Workspace Memory (`memory`).
enum GovernanceCommands {
    static let subcommands: Set<String> = ["permissions", "memory"]

    private static let valuedFlags: Set<String> = [
        "--config-dir", "--scope", "--target", "--ttl", "--arg-prefix",
        "--id", "--workspace", "--key", "--value", "--tag"
    ]

    private struct ParsedGovernanceArgs {
        var action: String?
        var values: [String: [String]] = [:]
        var boolFlags: Set<String> = []

        func first(_ flag: String) -> String? { values[flag]?.first }
        func all(_ flag: String) -> [String] { values[flag] ?? [] }
        func has(_ flag: String) -> Bool { boolFlags.contains(flag) || values[flag] != nil }
    }

    static func execute(subcommand: String, arguments: [String]) throws -> Int32 {
        if arguments.contains("--help") || arguments.contains("-h") {
            printHelp(for: subcommand)
            return 0
        }
        let parsed = try parseArguments(subcommand: subcommand, arguments: arguments)
        switch subcommand {
        case "permissions":
            return try runPermissions(parsed: parsed)
        case "memory":
            return try runMemory(parsed: parsed)
        default:
            return 2
        }
    }

    private static func runPermissions(parsed: ParsedGovernanceArgs) throws -> Int32 {
        let configDir = parsed.first("--config-dir").map {
            URL(fileURLWithPath: CorridorIdentity.expandUserPath($0), isDirectory: true)
        }
        let ledger = try PermissionGrantLedger(baseDirectory: configDir)
        let action = parsed.action ?? "list"

        switch action {
        case "list":
            let grants = try ledger.listAllGrants(includeInactive: parsed.has("--all"))
            let items: [[String: Any]] = grants.map { g in
                [
                    "grantId": g.grantId,
                    "scope": g.scope.rawValue,
                    "target": g.target,
                    "allowedArgPrefix": g.allowedArgPrefix,
                    "issuedBy": g.issuedBy.rawValue,
                    "createdAt": g.createdAt,
                    "expiresAt": g.expiresAt,
                    "revokedAt": g.revokedAt as Any,
                    "active": g.isActive()
                ]
            }
            writeJSON(["ok": true, "command": "permissions.list", "count": items.count, "grants": items])
            return 0

        case "grant":
            guard let scopeRaw = parsed.first("--scope"),
                  let scope = PermissionGrantScope(rawValue: scopeRaw) else {
                throw ServiceError.invalidArgument(
                    argument: "--scope",
                    reason: "Expected workspace_root, scoped_writes, command_prefix, clipboard, display_screenshot, or app_visibility."
                )
            }
            let target = parsed.first("--target") ?? "*"
            let ttl: Double
            if let rawTTL = parsed.first("--ttl") {
                guard let parsedTTL = Double(rawTTL) else {
                    throw ServiceError.invalidArgument(argument: "--ttl", reason: "Expected numeric seconds for --ttl.")
                }
                ttl = parsedTTL
            } else {
                ttl = PermissionGrantLedger.defaultTTLSeconds
            }
            let prefixes = parsed.all("--arg-prefix")
            if parsed.values["--arg-prefix"] != nil && prefixes.isEmpty {
                throw PermissionGrantError(code: .invalidGrantScope, reason: "At least one non-empty --arg-prefix value is required.")
            }
            let created = try ledger.issueGrant(
                scope: scope,
                target: target,
                allowedArgPrefix: prefixes,
                ttlSeconds: ttl,
                issuedBy: .humanCLI
            )
            writeJSON([
                "ok": true,
                "command": "permissions.grant",
                "grantId": created.grantId,
                "scope": created.scope.rawValue,
                "target": created.target,
                "allowedArgPrefix": created.allowedArgPrefix,
                "expiresAt": created.expiresAt,
                "recordHmacSha256": created.recordHmacSha256
            ])
            return 0

        case "revoke":
            guard let id = parsed.first("--id"), !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ServiceError.missingArgument(argument: "--id", usage: "corridor permissions revoke --id <grantId>")
            }
            let revoked = try ledger.revokeGrant(grantId: id)
            writeJSON(["ok": true, "command": "permissions.revoke", "grantId": id, "revoked": revoked])
            return 0

        case "revoke-all":
            let count = try ledger.revokeAll()
            writeJSON(["ok": true, "command": "permissions.revoke-all", "revokedCount": count])
            return 0

        default:
            throw ServiceError.invalidArgument(argument: action, reason: "Expected list, grant, revoke, or revoke-all.")
        }
    }

    private static func runMemory(parsed: ParsedGovernanceArgs) throws -> Int32 {
        let configDir = parsed.first("--config-dir").map {
            URL(fileURLWithPath: CorridorIdentity.expandUserPath($0), isDirectory: true)
        }
        let store = try WorkspaceMemoryStore(baseDirectory: configDir)
        let action = parsed.action ?? "list"
        let scope = parsed.first("--workspace") ?? "global"

        switch action {
        case "list":
            let entries = try store.listVerified(
                workspaceScope: parsed.first("--workspace"),
                tag: parsed.first("--tag")
            )
            let serialized = try JSONSerialization.jsonObject(with: JSONEncoder().encode(entries))
            writeJSON([
                "ok": true,
                "command": "memory.list",
                "authoritative": false,
                "count": entries.count,
                "entries": serialized
            ])
            return 0

        case "set", "upsert":
            guard let key = parsed.first("--key"),
                  let val = parsed.first("--value") else {
                throw ServiceError.missingArgument(
                    argument: "--key/--value",
                    usage: "corridor memory set --key <name> --value <note>"
                )
            }
            let saved = try store.upsert(
                workspaceScope: scope,
                key: key,
                value: val,
                tags: parsed.all("--tag"),
                updatedBy: "human_cli"
            )
            let serialized = try JSONSerialization.jsonObject(with: JSONEncoder().encode(saved))
            writeJSON(["ok": true, "command": "memory.set", "entry": serialized])
            return 0

        case "delete", "rm":
            guard let key = parsed.first("--key"), !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ServiceError.missingArgument(
                    argument: "--key",
                    usage: "corridor memory delete --key <name>"
                )
            }
            let deleted = try store.delete(workspaceScope: scope, key: key)
            writeJSON(["ok": true, "command": "memory.delete", "key": key, "workspace": scope, "deleted": deleted])
            return 0

        default:
            throw ServiceError.invalidArgument(argument: action, reason: "Expected list, set, or delete.")
        }
    }

    private static func parseArguments(subcommand: String, arguments: [String]) throws -> ParsedGovernanceArgs {
        let subIdx = arguments.firstIndex(of: subcommand) ?? 0
        var out = ParsedGovernanceArgs()
        var i = 1
        while i < arguments.count {
            if i == subIdx {
                i += 1
                continue
            }
            let tok = arguments[i]
            if valuedFlags.contains(tok) {
                guard i + 1 < arguments.count else {
                    throw ServiceError.missingArgument(argument: tok, usage: "Missing value for '\(tok)'.")
                }
                out.values[tok, default: []].append(arguments[i + 1])
                i += 2
                continue
            }
            if tok.hasPrefix("-") {
                out.boolFlags.insert(tok)
                i += 1
                continue
            }
            if i > subIdx && out.action == nil {
                out.action = tok
            }
            i += 1
        }
        return out
    }

    private static func writeJSON(_ dict: [String: Any]) {
        if let data = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]) {
            FileHandle.standardOutput.write(data)
            FileHandle.standardOutput.write(Data("\n".utf8))
        }
    }

    private static func printHelp(for sub: String) {
        let msg: String
        if sub == "permissions" {
            msg = """
            Usage:
              corridor permissions [--prompt]
              corridor permissions [list [--all] | grant --scope <scope> [--target <path>] [--ttl <sec>] [--arg-prefix <arg>] | revoke --id <grantId> | revoke-all]
            """
        } else {
            msg = "Usage: corridor \(sub) [list | set --key <name> --value <note> | delete --key <name>]"
        }
        FileHandle.standardOutput.write(Data((msg + "\n").utf8))
    }
}
