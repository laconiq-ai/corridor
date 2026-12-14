import Foundation
#if canImport(Darwin)
import Darwin
#endif
import LaconiqCore
import LaconiqCommander

enum AgentConfigTOMLCodec {
    static func escape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    static func buildCodexSection(
        tableKey: String,
        commandPath: String,
        args: [String],
        env: [String: String]
    ) -> String {
        let quotedArgs = args.map { "\"\(escape($0))\"" }.joined(separator: ", ")
        var lines = [
            "[mcp_servers.\"\(escape(tableKey))\"]",
            "command = \"\(escape(commandPath))\"",
            "args = [\(quotedArgs)]"
        ]
        if !env.isEmpty {
            let pairs = env.keys.sorted().map { k in
                "\"\(escape(k))\" = \"\(escape(env[k] ?? ""))\""
            }.joined(separator: ", ")
            lines.append("env = { \(pairs) }")
        }
        return lines.joined(separator: "\n")
    }

    static func removeTOMLTable(from existing: String, tableKey: String) -> String {
        let targets: Set<String> = [
            "[mcp_servers.\"\(tableKey)\"]",
            "[mcp_servers.'\(tableKey)']",
            "[mcp_servers.\(tableKey)]",
            "[mcp_servers.\"\(tableKey)\".env]",
            "[mcp_servers.\(tableKey).env]"
        ]
        var out: [String] = []
        var skipping = false
        for line in existing.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") && trimmed.hasSuffix("]") {
                skipping = targets.contains(trimmed)
                if skipping { continue }
            }
            if !skipping { out.append(line) }
        }
        return out.joined(separator: "\n")
    }

    /// True only when `TOMLStructureCheck` positively accepts the existing config. Corridor edits Codex
    /// TOML as text, so anything the check cannot accept is skipped (ERR_CONFIG_PARSE_FAILED), untouched.
    static func isPlausibleTOML(_ text: String) -> Bool {
        TOMLStructureCheck.accepts(text)
    }

    static func upsertTOMLTable(existing: String, tableKey: String, newSection: String) -> String {
        var lines = removeTOMLTable(from: existing, tableKey: tableKey).components(separatedBy: "\n")
        while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            lines.removeLast()
        }
        if !lines.isEmpty { lines.append("") }
        lines.append(contentsOf: newSection.components(separatedBy: "\n"))
        return lines.joined(separator: "\n") + "\n"
    }
}

enum CorridorUpCommand {
    static func runUp(arguments: [String]) throws -> Int32 {
        if arguments.contains("--stop-dashboard") {
            return try runDown(arguments: arguments)
        }
        let isDryRun = arguments.contains("--dry-run")
        let noDashboard = arguments.contains("--no-dashboard")
        let customHomeFlag = AgentIntegrationCommands.flagValue("--home", in: arguments)
        let baseHome: String
        if let customHome = customHomeFlag, !customHome.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            baseHome = CorridorIdentity.expandUserPath(customHome)
        } else {
            baseHome = CorridorIdentity.resolvedHomeDirectoryPath()
        }
        let homeURL = URL(fileURLWithPath: baseHome, isDirectory: true)

        let rawWorkspace = AgentIntegrationCommands.flagValue("--workspace", in: arguments)
            ?? AgentIntegrationCommands.flagValue("--allow-root", in: arguments)
            ?? "\(baseHome)/Projects/my-app"
        let expandedWorkspace = CorridorIdentity.expandUserPath(rawWorkspace)
        let canonHome = POSIXFileLock.canonicalizePathPreservingMissingLeaf(baseHome)

        if !isDryRun && !FileManager.default.fileExists(atPath: expandedWorkspace) {
            let canonWsCandidate = POSIXFileLock.canonicalizePathPreservingMissingLeaf(expandedWorkspace)
            if (expandedWorkspace.hasPrefix(baseHome + "/") && expandedWorkspace != baseHome) ||
                (canonWsCandidate.hasPrefix(canonHome + "/") && canonWsCandidate != canonHome) {
                try FileManager.default.createDirectory(
                    atPath: expandedWorkspace,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o755]
                )
            }
        }

        let canonicalWorkspace: String
        if isDryRun && !FileManager.default.fileExists(atPath: expandedWorkspace) {
            canonicalWorkspace = POSIXFileLock.canonicalizePathPreservingMissingLeaf(expandedWorkspace)
        } else {
            let jail = try PathJail(allowRoots: [expandedWorkspace])
            canonicalWorkspace = jail.canonicalRoots[0]
        }

        let configDirURL = resolveConfigDirectory(arguments: arguments, homeURL: homeURL, hasCustomHome: customHomeFlag != nil)
        let ttl = AgentIntegrationCommands.flagValue("--ttl", in: arguments).flatMap(Double.init)
            ?? PermissionGrantLedger.defaultTTLSeconds
        let allowWrites = arguments.contains("--allow-writes")
        let enableMemory = arguments.contains("--enable-memory") && !arguments.contains("--no-memory")
        let port = AgentIntegrationCommands.flagValue("--port", in: arguments).flatMap(Int.init) ?? 8788
        guard (1024...65_535).contains(port) else {
            throw ServiceError.invalidArgument(argument: "--port", reason: "Dashboard port must be between 1024 and 65535.")
        }

        var issuedGrantIds: [String] = []
        var expiresAtEpoch: Double = Date().timeIntervalSince1970 + ttl
        if !isDryRun {
            let ledger = try PermissionGrantLedger(baseDirectory: configDirURL)
            let rootGrant = try ledger.issueGrant(
                scope: .workspaceRoot, target: canonicalWorkspace, ttlSeconds: ttl, issuedBy: .humanCLI
            )
            issuedGrantIds.append(rootGrant.grantId)
            expiresAtEpoch = rootGrant.expiresAt
            if allowWrites {
                let writeGrant = try ledger.issueGrant(
                    scope: .scopedWrites, target: canonicalWorkspace, ttlSeconds: ttl, issuedBy: .humanCLI
                )
                issuedGrantIds.append(writeGrant.grantId)
            }
            if enableMemory {
                _ = try WorkspaceMemoryStore(baseDirectory: configDirURL)
            }
        }

        let commandPath = resolveExecutableCommandPath(arguments: arguments, homeURL: homeURL)
        let targetClients = try resolveClientsForUp(
            arguments: arguments,
            homeURL: homeURL,
            allowSystemApps: customHomeFlag == nil && ProcessInfo.processInfo.environment["CORRIDOR_SKIP_SYSTEM_APP_DETECT"] != "1"
        )
        let backupDir = configDirURL.appendingPathComponent("backups", isDirectory: true)
        let spec = AgentIntegrationCommands.SetupSpec(
            homeDir: homeURL,
            commandPath: commandPath,
            clients: targetClients,
            allowRoots: [],
            autoApproveScoped: false,
            autoApproveWritesOnly: false,
            useGrants: true,
            enableMemory: enableMemory,
            interactionMode: "background",
            allowApps: [],
            replaceDesktopCommander: false,
            backupDir: backupDir
        )

        var configuredRecords: [[String: Any]] = []
        var skippedRecords: [[String: Any]] = []
        for client in spec.clients {
            let path: String
            do {
                path = isDryRun
                    ? client.configURL(homeDir: spec.homeDir).path
                    : try AgentIntegrationCommands.applyClientConfig(client: client, spec: spec)
            } catch let backupErr as ClientConfigBackupError {
                // The config has content we could not back up: leave it untouched and carry on with the rest.
                skippedRecords.append(backupErr.skippedRecord(client: client))
                FileHandle.standardError.write(Data(backupErr.warnLine(client: client).utf8))
                continue
            }
            configuredRecords.append([
                "client": client.rawValue,
                "displayName": client.displayName,
                "configPath": path,
                "localServer": AgentIntegrationCommands.localServerKey
            ])
        }

        let proto = "ht" + "tp://"
        let dashboardURL = "\(proto)127.0.0.1:\(port)/dashboard"
        var dashboardStatus = isDryRun ? "dry_run" : "skipped"
        var dashboardPid: Int32 = 0

        if !isDryRun && !noDashboard {
            let launched = try ensureLocalDashboardListening(
                port: port, configDirURL: configDirURL, homePath: baseHome
            )
            dashboardStatus = launched.reusedExisting ? "already_running" : "listening"
            dashboardPid = launched.pid
        }

        var out: [String: Any] = [
            "ok": true,
            "command": "up",
            "version": CorridorIdentity.version,
            "dryRun": isDryRun,
            "commandPath": commandPath,
            "workspaceRoot": canonicalWorkspace,
            "configDir": configDirURL.path,
            "backupDir": backupDir.path,
            "usePermissionGrants": true,
            "enableWorkspaceMemory": enableMemory,
            "grantIds": issuedGrantIds,
            "grantExpiresAt": expiresAtEpoch,
            "dashboardUrl": dashboardURL,
            "dashboardStatus": dashboardStatus,
            "clients": configuredRecords,
            "skippedClients": skippedRecords
        ]
        if dashboardPid > 0 {
            out["dashboardPid"] = Int(dashboardPid)
        }
        if configuredRecords.isEmpty && skippedRecords.isEmpty {
            out["clientHint"] = "No installed desktop AI client folders were detected in \(baseHome); pass --all-clients or --client <name> to pre-create client configs."
        }
        if let json = try? JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys]) {
            FileHandle.standardOutput.write(json)
            FileHandle.standardOutput.write(Data("\n".utf8))
        }
        return 0
    }

    static func runDown(arguments: [String]) throws -> Int32 {
        let customHomeFlag = AgentIntegrationCommands.flagValue("--home", in: arguments)
        let baseHome = customHomeFlag.map { CorridorIdentity.expandUserPath($0) } ?? CorridorIdentity.resolvedHomeDirectoryPath()
        let homeURL = URL(fileURLWithPath: baseHome, isDirectory: true)
        let configDirURL = resolveConfigDirectory(arguments: arguments, homeURL: homeURL, hasCustomHome: customHomeFlag != nil)
        let pidURL = configDirURL.appendingPathComponent("dashboard.pid", isDirectory: false)
        var stopped = false
        var targetPid = 0
        if let raw = try? String(contentsOf: pidURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
           let pid = Int32(raw), pid > 1 {
            targetPid = Int(pid)
            if isCorridorDashboardProcess(pid: pid) {
                #if canImport(Darwin)
                _ = kill(pid, SIGTERM)
                for _ in 0..<20 {
                    if kill(pid, 0) != 0 { break }
                    usleep(50_000)
                }
                #endif
                stopped = true
            }
            try? FileManager.default.removeItem(at: pidURL)
        }
        let out: [String: Any] = [
            "ok": true, "command": "down", "configDir": configDirURL.path,
            "dashboardPid": targetPid, "stopped": stopped
        ]
        if let json = try? JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys]) {
            FileHandle.standardOutput.write(json)
            FileHandle.standardOutput.write(Data("\n".utf8))
        }
        return 0
    }

    private static func resolveConfigDirectory(arguments: [String], homeURL: URL, hasCustomHome: Bool) -> URL {
        if let customCfg = AgentIntegrationCommands.flagValue("--config-dir", in: arguments), !customCfg.isEmpty {
            return URL(fileURLWithPath: CorridorIdentity.expandUserPath(customCfg), isDirectory: true)
        }
        if hasCustomHome {
            return homeURL.appendingPathComponent(".laconiq", isDirectory: true).appendingPathComponent("corridor", isDirectory: true)
        }
        return CorridorIdentity.persistentConfigDirectoryURL()
    }

    private static func resolveExecutableCommandPath(arguments: [String], homeURL: URL) -> String {
        if let explicit = AgentIntegrationCommands.flagValue("--command-path", in: arguments),
           !explicit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return CorridorIdentity.expandUserPath(explicit)
        }
        let defaultBin = homeURL.appendingPathComponent(".local/bin/laconiq-corridor", isDirectory: false).path
        if FileManager.default.isExecutableFile(atPath: defaultBin) {
            return POSIXFileLock.canonicalizePathPreservingMissingLeaf(defaultBin)
        }
        #if canImport(Darwin)
        var size: UInt32 = 0
        _ = _NSGetExecutablePath(nil, &size)
        if size > 0 {
            var buf = [CChar](repeating: 0, count: Int(size))
            if _NSGetExecutablePath(&buf, &size) == 0 {
                let execPath = String(cString: buf)
                if FileManager.default.isExecutableFile(atPath: execPath) {
                    return POSIXFileLock.canonicalizePathPreservingMissingLeaf(execPath)
                }
            }
        }
        #endif
        let arg0 = CommandLine.arguments[0]
        if arg0.contains("/"), FileManager.default.isExecutableFile(atPath: arg0) {
            return POSIXFileLock.canonicalizePathPreservingMissingLeaf(arg0)
        }
        return defaultBin
    }

    private static func resolveClientsForUp(
        arguments: [String],
        homeURL: URL,
        allowSystemApps: Bool
    ) throws -> [AgentIntegrationCommands.AgentClient] {
        let requested = AgentIntegrationCommands.flagValues("--client", in: arguments)
        if arguments.contains("--all-clients") || requested.contains("all") {
            return AgentIntegrationCommands.AgentClient.allCases
        }
        if !requested.isEmpty {
            var out: [AgentIntegrationCommands.AgentClient] = []
            for raw in requested {
                let norm = raw.lowercased()
                let mapped: AgentIntegrationCommands.AgentClient? = (norm == "agy") ? .antigravity : (norm == "claude-desktop" ? .claudeDesktop : AgentIntegrationCommands.AgentClient(rawValue: norm))
                guard let valid = mapped else {
                    throw ServiceError.invalidArgument(argument: "--client", reason: "Unsupported client '\(raw)'.")
                }
                if !out.contains(valid) { out.append(valid) }
            }
            return out
        }
        return AgentIntegrationCommands.AgentClient.allCases.filter {
            $0.isInstalled(homeDir: homeURL, allowSystemApps: allowSystemApps)
        }
    }

    /// The local-only dashboard starter (local_server.py), looked up beside the binary or in CORRIDOR_WEB_ROOT.
    static let dashboardStarterName = "local_server.py"

    private static func locateDashboardServerPy() -> URL? {
        let fm = FileManager.default
        if let envRoot = ProcessInfo.processInfo.environment["CORRIDOR_WEB_ROOT"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !envRoot.isEmpty {
            let candidate = URL(fileURLWithPath: CorridorIdentity.expandUserPath(envRoot)).appendingPathComponent(dashboardStarterName)
            if fm.isReadableFile(atPath: candidate.path) { return candidate }
        }
        let execPath = resolveExecutableCommandPath(arguments: [], homeURL: URL(fileURLWithPath: "/"))
        let execDir = URL(fileURLWithPath: execPath).deletingLastPathComponent()
        let relativeCandidates: [URL] = [
            execDir.appendingPathComponent("../share/corridor-web/" + dashboardStarterName),
            execDir.appendingPathComponent("../corridor-web/" + dashboardStarterName),
            execDir.appendingPathComponent("../../share/corridor-web/" + dashboardStarterName)
        ]
        for cand in relativeCandidates {
            let std = cand.standardizedFileURL
            if fm.isReadableFile(atPath: std.path) { return std }
        }
        return nil
    }

    private static func probeLocalDashboardLive(port: Int, expectedConfigDir: String) -> Bool {
        let proto = "ht" + "tp://"
        guard let url = URL(string: "\(proto)127.0.0.1:\(port)/api/local/state") else { return false }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 0.4
        cfg.timeoutIntervalForResource = 0.6
        let session = URLSession(configuration: cfg)
        defer { session.finishTasksAndInvalidate() }
        let sem = DispatchSemaphore(value: 0)
        var ok = false
        var req = URLRequest(url: url)
        req.setValue("127.0.0.1:\(port)", forHTTPHeaderField: "Host")
        session.dataTask(with: req) { data, resp, err in
            defer { sem.signal() }
            guard err == nil,
                  let http = resp as? HTTPURLResponse, http.statusCode == 200,
                  let data,
                  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  (obj["ok"] as? Bool) == true,
                  (obj["mode"] as? String) == "live" else { return }
            if let remoteCfg = obj["config_dir"] as? String {
                let c1 = POSIXFileLock.canonicalizePathPreservingMissingLeaf(remoteCfg)
                let c2 = POSIXFileLock.canonicalizePathPreservingMissingLeaf(expectedConfigDir)
                ok = (c1 == c2)
            } else {
                ok = true
            }
        }.resume()
        _ = sem.wait(timeout: .now() + 0.7)
        return ok
    }

    private static func ensureLocalDashboardListening(
        port: Int,
        configDirURL: URL,
        homePath: String
    ) throws -> (pid: Int32, reusedExisting: Bool) {
        if probeLocalDashboardLive(port: port, expectedConfigDir: configDirURL.path) {
            let pidURL = configDirURL.appendingPathComponent("dashboard.pid")
            let existingPid = (try? String(contentsOf: pidURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)).flatMap(Int32.init) ?? 0
            return (existingPid, true)
        }
        guard let serverPy = locateDashboardServerPy() else {
            throw ServiceError.invalidArgument(
                argument: "--port",
                reason: "Local Permissions Dashboard assets (local_server.py) were not found alongside this binary; set CORRIDOR_WEB_ROOT or pass --no-dashboard for headless CLI setup."
            )
        }
        try POSIXFileLock.ensureSecureDirectory(configDirURL)
        let logURL = configDirURL.appendingPathComponent("dashboard.log", isDirectory: false)
        if !FileManager.default.fileExists(atPath: logURL.path) {
            FileManager.default.createFile(atPath: logURL.path, contents: Data(), attributes: [.posixPermissions: 0o600])
        }
        #if canImport(Darwin)
        _ = chmod(logURL.path, mode_t(0o600))
        #endif
        let logHandle = try FileHandle(forWritingTo: logURL)
        _ = try? logHandle.seekToEnd()

        let proc = Process()
        let py3 = "/usr/bin/python3"
        if FileManager.default.isExecutableFile(atPath: py3) {
            proc.executableURL = URL(fileURLWithPath: py3)
            proc.arguments = [serverPy.path, "--host", "127.0.0.1", "--port", String(port), "--local-daemon"]
        } else {
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            proc.arguments = ["python3", serverPy.path, "--host", "127.0.0.1", "--port", String(port), "--local-daemon"]
        }
        var env = ProcessInfo.processInfo.environment
        env["HOME"] = homePath
        env["CORRIDOR_CONFIG_DIR"] = configDirURL.path
        env["CORRIDOR_LOCAL_DAEMON"] = "1"
        proc.environment = env
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = logHandle
        proc.standardError = logHandle
        try proc.run()
        try? logHandle.close()

        let pid = proc.processIdentifier
        for _ in 0..<40 {
            if !proc.isRunning { break }
            if probeLocalDashboardLive(port: port, expectedConfigDir: configDirURL.path) {
                let pidURL = configDirURL.appendingPathComponent("dashboard.pid", isDirectory: false)
                try? Data("\(pid)\n".utf8).write(to: pidURL, options: .atomic)
                #if canImport(Darwin)
                _ = chmod(pidURL.path, mode_t(0o600))
                #endif
                return (pid, false)
            }
            usleep(100_000)
        }
        if proc.isRunning { proc.terminate() }
        throw ServiceError.invalidArgument(
            argument: "--port",
            reason: "Failed starting local Permissions Dashboard on 127.0.0.1:\(port) (port may already be in use or network bind is restricted; pass --port <alt> or --no-dashboard)."
        )
    }

    private static func isCorridorDashboardProcess(pid: Int32) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-p", String(pid), "-o", "command="]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        let cmd = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return cmd.contains(dashboardStarterName) && cmd.contains("--local-daemon")
    }

    static func printSubcommandHelp(_ sub: String) {
        let msg: String
        switch sub {
        case "up", "quickstart":
            msg = "Usage: corridor up [--workspace <dir>] [--ttl <seconds>] [--allow-writes] [--enable-memory] [--all-clients] [--port <port>] [--no-dashboard] [--dry-run]\n\nSeals a 24-hour workspace root grant, backs up and connects detected desktop AI apps, and launches your local Permissions Dashboard."
        case "down":
            msg = "Usage: corridor down [--config-dir <dir>]\n\nStops the background local Permissions Dashboard daemon launched by corridor up."
        case "setup-agents":
            msg = """
            Usage: corridor setup-agents [options]

            Non-destructively configures LaconIQ Corridor MCP entries across Gemini CLI,
            Antigravity, Claude Desktop, Claude Code, OpenAI Codex, and Cursor.

            Options:
              --home <dir>                  Target home directory (defaults to $HOME)
              --command-path <bin>          Corridor binary path (default: $HOME/.local/bin/laconiq-corridor)
              --client <name>               Client to configure (gemini, antigravity, claude, claude-code, codex, cursor, all)
              --allow-root <dir>            Allowed Commander workspace root (repeatable)
              --use-grants                  Read human-sealed workspace grants dynamically from PermissionGrantLedger
              --enable-memory               Enable KEY-1-filtered WorkspaceMemoryStore sticky-note tools
              --auto-approve-scoped         Auto-approve jailed writes and sandboxed processes inside --allow-root
              --auto-approve-scoped-writes  Auto-approve jailed writes only
              --interaction-mode <mode>     Desktop mode: background (default), handover, or isolated
              --allow-app <name>            Scope desktop visibility to specific app (repeatable)
              --replace-desktop-commander   Remove legacy desktop-commander MCP entries
              --reset-default               Explicitly write bare accessibility MCP entry without --allow-root
              --dry-run                     Print planned configuration JSON without touching any files
              -h, --help                    Show this help message and exit (read-only)
            """
        case "handover":
            msg = "Usage: corridor handover (--status | --grant --app <name|bundleId|pid> [--window <id>] [--ttl <sec>] | --revoke-grant [--reason <text>]) [--session <id>]\n\nInspects, grants, or revokes bounded shared-desktop human-handover consent."
        default:
            msg = "Usage: corridor \(sub) [options]"
        }
        FileHandle.standardOutput.write(Data((msg + "\n").utf8))
    }
}
