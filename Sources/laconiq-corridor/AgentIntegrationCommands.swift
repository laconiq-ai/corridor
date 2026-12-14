import Foundation
import LaconiqCore
import LaconiqCommander
#if os(macOS)
import LaconiqMacOS
#endif

/// A client config that has content but could not be backed up (or read). The config is left untouched
/// and the client is reported as skipped, so the backup that the docs promise always exists before an edit.
/// A config path that is a symbolic link (dangling or not) is never followed or replaced: it carries
/// `symlinkCode` instead, so the link and whatever it points to stay exactly as they were.
struct ClientConfigBackupError: Error {
    static let code = "ERR_CONFIG_BACKUP_FAILED"
    static let symlinkCode = "ERR_CONFIG_SYMLINK_SKIPPED"
    /// The config (or its directory) could not be written; the client is skipped and the file is unchanged.
    static let writeCode = "ERR_CONFIG_WRITE_FAILED"
    /// The existing config is not a valid JSON object, not plausible TOML, or not readable; left untouched.
    static let parseCode = "ERR_CONFIG_PARSE_FAILED"
    let configPath: String
    let reason: String
    var code: String = ClientConfigBackupError.code

    func skippedRecord(client: AgentIntegrationCommands.AgentClient) -> [String: Any] {
        ["client": client.rawValue, "displayName": client.displayName, "configPath": configPath,
         "code": code, "reason": reason]
    }

    func warnLine(client: AgentIntegrationCommands.AgentClient) -> String {
        "warning: \(code): skipped \(client.displayName); \(configPath) was not changed. \(reason)\n"
    }
}

enum AgentIntegrationCommands {
    static let localServerKey = "laconiq-corridor"
    static let legacyDesktopCommanderKeys: Set<String> = [
        "desktop-commander",
        "desktopCommander",
        "desktop_commander",
        "@wonderwhy-er/desktop-commander"
    ]

    enum AgentClient: String, CaseIterable {
        case gemini = "gemini"
        case antigravity = "antigravity"
        case claudeDesktop = "claude"
        case claudeCode = "claude-code"
        case codex = "codex"
        case cursor = "cursor"

        var displayName: String {
            switch self {
            case .gemini: return "Gemini"
            case .antigravity: return "Antigravity"
            case .claudeDesktop: return "Claude Desktop"
            case .claudeCode: return "Claude Code"
            case .codex: return "OpenAI Codex"
            case .cursor: return "Cursor"
            }
        }

        func configURL(homeDir: URL) -> URL {
            switch self {
            case .gemini:
                return homeDir
                    .appendingPathComponent(".gemini", isDirectory: true)
                    .appendingPathComponent("settings.json", isDirectory: false)
            case .antigravity:
                return homeDir
                    .appendingPathComponent(".gemini", isDirectory: true)
                    .appendingPathComponent("antigravity", isDirectory: true)
                    .appendingPathComponent("mcp_config.json", isDirectory: false)
            case .claudeDesktop:
                return homeDir
                    .appendingPathComponent("Library", isDirectory: true)
                    .appendingPathComponent("Application Support", isDirectory: true)
                    .appendingPathComponent("Claude", isDirectory: true)
                    .appendingPathComponent("claude_desktop_config.json", isDirectory: false)
            case .claudeCode:
                return homeDir
                    .appendingPathComponent(".claude.json", isDirectory: false)
            case .codex:
                return homeDir
                    .appendingPathComponent(".codex", isDirectory: true)
                    .appendingPathComponent("config.toml", isDirectory: false)
            case .cursor:
                return homeDir
                    .appendingPathComponent(".cursor", isDirectory: true)
                    .appendingPathComponent("mcp.json", isDirectory: false)
            }
        }

        func isInstalled(homeDir: URL, allowSystemApps: Bool) -> Bool {
            let fm = FileManager.default
            if fm.fileExists(atPath: configURL(homeDir: homeDir).path) { return true }
            switch self {
            case .gemini:
                return fm.fileExists(atPath: homeDir.appendingPathComponent(".gemini").path)
            case .antigravity:
                return fm.fileExists(atPath: homeDir.appendingPathComponent(".gemini/antigravity").path)
            case .claudeDesktop:
                if fm.fileExists(atPath: homeDir.appendingPathComponent("Library/Application Support/Claude").path) { return true }
                return allowSystemApps && fm.fileExists(atPath: "/Applications/Claude.app")
            case .claudeCode:
                return fm.fileExists(atPath: homeDir.appendingPathComponent(".claude").path)
            case .codex:
                return fm.fileExists(atPath: homeDir.appendingPathComponent(".codex").path)
            case .cursor:
                if fm.fileExists(atPath: homeDir.appendingPathComponent(".cursor").path) { return true }
                return allowSystemApps && fm.fileExists(atPath: "/Applications/Cursor.app")
            }
        }
    }

    struct SetupSpec {
        let homeDir: URL
        let commandPath: String
        let clients: [AgentClient]
        let allowRoots: [String]
        let autoApproveScoped: Bool
        let autoApproveWritesOnly: Bool
        let useGrants: Bool
        let enableMemory: Bool
        let interactionMode: String
        let allowApps: [String]
        let replaceDesktopCommander: Bool
        let backupDir: URL?

        var localArgs: [String] {
            var args: [String] = []
            if !allowRoots.isEmpty || useGrants {
                args.append(contentsOf: ["--profile", "commander"])
                if useGrants {
                    args.append("--use-grants")
                }
                if enableMemory {
                    args.append("--enable-memory")
                }
                for root in allowRoots {
                    args.append(contentsOf: ["--allow-root", root])
                }
                if autoApproveScoped {
                    args.append("--auto-approve-scoped")
                } else if autoApproveWritesOnly {
                    args.append("--auto-approve-scoped-writes")
                }
            }
            if !interactionMode.isEmpty && interactionMode != "background" {
                args.append(contentsOf: ["--interaction-mode", interactionMode])
            }
            for app in allowApps {
                args.append(contentsOf: ["--allow-app", app])
            }
            args.append("mcp")
            return args
        }

    }

    static func runUp(arguments: [String]) throws -> Int32 {
        try CorridorUpCommand.runUp(arguments: arguments)
    }

    // MARK: - `corridor setup-agents`

    static func runSetupAgents(arguments: [String]) throws -> Int32 {
        if arguments.contains("--help") || arguments.contains("-h") {
            return 0
        }

        let knownValuedFlags: Set<String> = [
            "--home", "--command-path", "--client", "--allow-root",
            "--interaction-mode", "--allow-app"
        ]
        let knownBoolFlags: Set<String> = [
            "--auto-approve-scoped", "--auto-approve-scoped-writes",
            "--use-grants", "--enable-memory",
            "--replace-desktop-commander", "--reset-default", "--dry-run", "--mock"
        ]
        if let subIdx = arguments.firstIndex(of: "setup-agents") {
            var i = 1
            while i < arguments.count {
                if i == subIdx {
                    i += 1
                    continue
                }
                let tok = arguments[i]
                if knownValuedFlags.contains(tok) {
                    guard i + 1 < arguments.count, !arguments[i + 1].hasPrefix("-") else {
                        throw ServiceError.invalidArgument(
                            argument: tok,
                            reason: "Missing value for '\(tok)'. Run 'corridor setup-agents --help' for usage."
                        )
                    }
                    i += 2
                    continue
                }
                if knownBoolFlags.contains(tok) {
                    i += 1
                    continue
                }
                throw ServiceError.invalidArgument(
                    argument: tok,
                    reason: "Unknown option '\(tok)' for setup-agents. Run 'corridor setup-agents --help' for usage."
                )
            }
        }
        let isDryRun = arguments.contains("--dry-run")
        let resetDefault = arguments.contains("--reset-default")

        let homeDir: URL
        if let customHome = flagValue("--home", in: arguments),
           !customHome.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            homeDir = URL(fileURLWithPath: CorridorIdentity.expandUserPath(customHome), isDirectory: true)
        } else if let envHome = ProcessInfo.processInfo.environment["HOME"]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !envHome.isEmpty {
            homeDir = URL(fileURLWithPath: envHome, isDirectory: true)
        } else {
            homeDir = FileManager.default.homeDirectoryForCurrentUser
        }

        let defaultBin = homeDir
            .appendingPathComponent(".local/bin/laconiq-corridor", isDirectory: false)
            .path
        let commandPath = flagValue("--command-path", in: arguments) ?? defaultBin

        let requestedClients = flagValues("--client", in: arguments)
        let clients: [AgentClient]
        if requestedClients.isEmpty || requestedClients.contains("all") {
            clients = AgentClient.allCases
        } else {
            var resolved: [AgentClient] = []
            for raw in requestedClients {
                let norm = raw.lowercased()
                let mapped: AgentClient?
                switch norm {
                case "agy": mapped = .antigravity
                case "claude-desktop": mapped = .claudeDesktop
                default: mapped = AgentClient(rawValue: norm)
                }
                guard let valid = mapped else {
                    throw ServiceError.invalidArgument(
                        argument: "--client",
                        reason: "Unsupported client '\(raw)'. Expected gemini, antigravity, claude, claude-code, codex, cursor, or all."
                    )
                }
                if !resolved.contains(valid) {
                    resolved.append(valid)
                }
            }
            clients = resolved
        }

        let rawRoots = flagValues("--allow-root", in: arguments)
        let expandedRoots = rawRoots.map { CorridorIdentity.expandUserPath($0) }
        let autoApproveScoped = arguments.contains("--auto-approve-scoped")
        let autoApproveWritesOnly = arguments.contains("--auto-approve-scoped-writes")
        let useGrants = arguments.contains("--use-grants")
        let enableMemory = arguments.contains("--enable-memory")
        let explicitInteractionMode = flagValue("--interaction-mode", in: arguments)
        let interactionMode = (explicitInteractionMode ?? "background").lowercased()
        let allowApps = flagValues("--allow-app", in: arguments)
        let replaceDC = arguments.contains("--replace-desktop-commander")

        let hasExplicitConfigIntent =
            !rawRoots.isEmpty ||
            replaceDC ||
            autoApproveScoped ||
            autoApproveWritesOnly ||
            useGrants ||
            enableMemory ||
            !allowApps.isEmpty ||
            explicitInteractionMode != nil ||
            resetDefault ||
            isDryRun
        if !hasExplicitConfigIntent {
            throw ServiceError.invalidArgument(
                argument: "setup-agents",
                reason: "Refusing bare 'setup-agents' without configuration flags to protect existing MCP settings. Pass --allow-root <dir>, --use-grants, --dry-run, or --reset-default."
            )
        }
        let backupDir = homeDir
            .appendingPathComponent(".laconiq", isDirectory: true)
            .appendingPathComponent("corridor", isDirectory: true)
            .appendingPathComponent("backups", isDirectory: true)

        let spec = SetupSpec(
            homeDir: homeDir,
            commandPath: commandPath,
            clients: clients,
            allowRoots: expandedRoots,
            autoApproveScoped: autoApproveScoped,
            autoApproveWritesOnly: autoApproveWritesOnly,
            useGrants: useGrants,
            enableMemory: enableMemory,
            interactionMode: interactionMode,
            allowApps: allowApps,
            replaceDesktopCommander: replaceDC,
            backupDir: backupDir
        )

        var configuredRecords: [[String: Any]] = []
        var skippedRecords: [[String: Any]] = []
        for client in spec.clients {
            let path: String
            do {
                path = isDryRun ? client.configURL(homeDir: spec.homeDir).path : try applyClientConfig(client: client, spec: spec)
            } catch let backupErr as ClientConfigBackupError {
                skippedRecords.append(backupErr.skippedRecord(client: client))
                FileHandle.standardError.write(Data(backupErr.warnLine(client: client).utf8))
                continue
            }
            configuredRecords.append([
                "client": client.rawValue,
                "displayName": client.displayName,
                "configPath": path,
                "localServer": localServerKey
            ])
        }

        let out: [String: Any] = [
            "ok": true,
            "command": "setup-agents",
            "dryRun": isDryRun,
            "commandPath": spec.commandPath,
            "localArgs": spec.localArgs,
            "autoApproveScoped": spec.autoApproveScoped,
            "usePermissionGrants": spec.useGrants,
            "enableWorkspaceMemory": spec.enableMemory,
            "replacedDesktopCommander": spec.replaceDesktopCommander,
            "clients": configuredRecords,
            "skippedClients": skippedRecords
        ]
        if let json = try? JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys]) {
            FileHandle.standardOutput.write(json)
            FileHandle.standardOutput.write(Data("\n".utf8))
        }
        return 0
    }

    /// Copies a config that has content into `backupDir` before it is edited. Any failure (an unreadable
    /// config, a backup directory that cannot be created, or a backup that cannot be written in full)
    /// throws `ClientConfigBackupError` before the config is touched. An absent or empty config needs no backup.
    static func backUpExistingConfig(client: AgentClient, configURL: URL, backupDir: URL) throws {
        guard FileManager.default.fileExists(atPath: configURL.path) else { return }
        let priorBytes: Data
        do {
            priorBytes = try Data(contentsOf: configURL)
        } catch {
            throw ClientConfigBackupError(configPath: configURL.path, reason: "The config could not be read, so no backup could be made: \(error.localizedDescription)")
        }
        guard !priorBytes.isEmpty else { return }
        let stamp = Int(Date().timeIntervalSince1970)
        let bakURL = backupDir.appendingPathComponent("\(client.rawValue)-\(stamp).bak", isDirectory: false)
        do {
            try FileManager.default.createDirectory(at: backupDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try priorBytes.write(to: bakURL, options: .atomic)
            _ = chmod(bakURL.path, mode_t(0o600))
            guard (try? Data(contentsOf: bakURL)) == priorBytes else {
                throw CocoaError(.fileWriteUnknown)
            }
        } catch {
            throw ClientConfigBackupError(configPath: configURL.path, reason: "The backup \(bakURL.path) could not be written: \(error.localizedDescription)")
        }
    }

    static func applyClientConfig(client: AgentClient, spec: SetupSpec) throws -> String {
        let configURL = client.configURL(homeDir: spec.homeDir)
        // lstat, not fileExists: fileExists follows links and calls a dangling link absent, which would
        // let the atomic write below replace the link without any backup.
        var linkInfo = stat()
        if lstat(configURL.path, &linkInfo) == 0, (linkInfo.st_mode & S_IFMT) == S_IFLNK {
            throw ClientConfigBackupError(
                configPath: configURL.path,
                reason: "The config path is a symbolic link; Corridor does not follow or replace links. Add the entry by hand.",
                code: ClientConfigBackupError.symlinkCode
            )
        }
        do {
            try FileManager.default.createDirectory(
                at: configURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
        } catch {
            throw ClientConfigBackupError(configPath: configURL.path,
                                          reason: "The config directory could not be created: \(error.localizedDescription)",
                                          code: ClientConfigBackupError.writeCode)
        }
        if let bDir = spec.backupDir {
            try backUpExistingConfig(client: client, configURL: configURL, backupDir: bDir)
        }

        switch client {
        case .gemini, .antigravity, .claudeDesktop, .claudeCode, .cursor:
            var root: [String: Any] = [:]
            if FileManager.default.fileExists(atPath: configURL.path),
               let existingData = try readExistingConfig(configURL),
               !existingData.isEmpty {
                guard let parsed = try? JSONSerialization.jsonObject(with: existingData) as? [String: Any] else {
                    throw ClientConfigBackupError(configPath: configURL.path,
                                                  reason: "The config is not a valid JSON object; fix it or add the entry by hand.",
                                                  code: ClientConfigBackupError.parseCode)
                }
                root = parsed
            }

            var mcpServers = (root["mcpServers"] as? [String: Any]) ?? [:]
            if spec.replaceDesktopCommander {
                for legacyKey in legacyDesktopCommanderKeys {
                    mcpServers.removeValue(forKey: legacyKey)
                }
            }

            mcpServers[localServerKey] = [
                "command": spec.commandPath,
                "args": spec.localArgs
            ]

            root["mcpServers"] = mcpServers
            var outData = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
            outData.append(0x0A)
            try writeConfig(outData, to: configURL)
            if client == .claudeCode || client == .antigravity || client == .gemini {
                _ = chmod(configURL.path, mode_t(0o600))
            }

        case .codex:
            var text = ""
            if FileManager.default.fileExists(atPath: configURL.path), let existing = try readExistingConfig(configURL), !existing.isEmpty {
                guard let decoded = String(data: existing, encoding: .utf8),
                      AgentConfigTOMLCodec.isPlausibleTOML(decoded) else {
                    throw ClientConfigBackupError(configPath: configURL.path,
                                                  reason: "The config is not readable TOML; fix it or add the entry by hand.",
                                                  code: ClientConfigBackupError.parseCode)
                }
                text = decoded
            }
            if spec.replaceDesktopCommander {
                for legacyKey in legacyDesktopCommanderKeys {
                    text = AgentConfigTOMLCodec.removeTOMLTable(from: text, tableKey: legacyKey)
                }
            }
            let localSection = AgentConfigTOMLCodec.buildCodexSection(
                tableKey: localServerKey, commandPath: spec.commandPath, args: spec.localArgs, env: [:]
            )
            text = AgentConfigTOMLCodec.upsertTOMLTable(existing: text, tableKey: localServerKey, newSection: localSection)
            try writeConfig(Data(text.utf8), to: configURL)
            _ = chmod(configURL.path, mode_t(0o600))
        }

        return configURL.path
    }

    /// Reads an existing config. An unreadable config is skipped (never replaced with a fresh one).
    private static func readExistingConfig(_ configURL: URL) throws -> Data? {
        do {
            return try Data(contentsOf: configURL)
        } catch {
            throw ClientConfigBackupError(configPath: configURL.path,
                                          reason: "The config could not be read: \(error.localizedDescription)",
                                          code: ClientConfigBackupError.parseCode)
        }
    }

    /// Atomic write; a failure (for example a read-only config directory) skips the client, file unchanged.
    private static func writeConfig(_ data: Data, to configURL: URL) throws {
        do {
            try data.write(to: configURL, options: .atomic)
        } catch {
            throw ClientConfigBackupError(configPath: configURL.path,
                                          reason: "The config could not be written: \(error.localizedDescription)",
                                          code: ClientConfigBackupError.writeCode)
        }
    }

    /// Splits every `--flag=value` into `--flag value`, so commands accept the equals form for
    /// every value flag instead of silently ignoring it. An empty `--flag=` is a usage error (exit 2) naming
    /// the flag.
    static func normalizeEqualsFlags(_ args: [String]) throws -> [String] {
        var out: [String] = []
        var passthrough = false
        for arg in args {
            if passthrough || !arg.hasPrefix("--") || arg == "--" {
                if arg == "--" { passthrough = true }
                out.append(arg)
                continue
            }
            guard let eq = arg.firstIndex(of: "="), arg.index(arg.startIndex, offsetBy: 2) < eq else {
                out.append(arg)
                continue
            }
            let name = String(arg[..<eq])
            let value = String(arg[arg.index(after: eq)...])
            if value.isEmpty {
                throw ServiceError.invalidArgument(argument: name, reason: "\(name)= needs a value; use \(name) <value> or \(name)=<value>.")
            }
            out.append(name)
            out.append(value)
        }
        return out
    }

    static func flagValue(_ flag: String, in args: [String]) -> String? {
        guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
        let v = args[idx + 1]
        return v.hasPrefix("-") ? nil : v
    }

    static func flagValues(_ flag: String, in args: [String]) -> [String] {
        var out: [String] = []
        var i = 0
        while i < args.count {
            if args[i] == flag && i + 1 < args.count && !args[i + 1].hasPrefix("-") {
                out.append(args[i + 1])
                i += 2
            } else {
                i += 1
            }
        }
        return out
    }
}
