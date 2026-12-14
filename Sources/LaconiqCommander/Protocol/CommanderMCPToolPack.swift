import Foundation
import LaconiqCore

/// MCP extension tool pack dispatching all 14 LaconIQ Corridor Phase 4 (`LaconiqCommander`) tools
/// plus the 3 opt-in v1.3 non-authoritative Workspace Memory tools when `enableWorkspaceMemory` is true.
public final class CommanderMCPToolPack: MCPExtensionToolPack, @unchecked Sendable {
    public let config: CommanderProfileConfig
    public let jail: PathJail
    public let readService: FSReadAndSearchService
    public let mutationService: FSMutationService
    public let processSupervisor: ProcessSupervisor
    public let commanderDriver: CommanderDriverProtocol
    public let approvalStore: ApprovalStoreProtocol
    public let permissionLedger: PermissionGrantLedger?
    public let memoryStore: WorkspaceMemoryStore?

    public var canonicalAllowRootsDigest: String {
        CommanderProfileConfig.computeAllowRootsDigest(jail.canonicalRoots)
    }

    public init(
        config: CommanderProfileConfig,
        commanderDriver: CommanderDriverProtocol,
        approvalStore: ApprovalStoreProtocol,
        policyGate: CommandPolicyGate = CommandPolicyGate(),
        permissionLedger: PermissionGrantLedger? = nil,
        memoryStore: WorkspaceMemoryStore? = nil
    ) throws {
        let resolvedLedger: PermissionGrantLedger?
        if let explicitLedger = permissionLedger {
            resolvedLedger = explicitLedger
        } else if config.usePermissionGrants {
            resolvedLedger = try PermissionGrantLedger()
        } else {
            resolvedLedger = nil
        }

        let resolvedMemory: WorkspaceMemoryStore?
        if let explicitMem = memoryStore {
            resolvedMemory = explicitMem
        } else if config.enableWorkspaceMemory {
            resolvedMemory = try WorkspaceMemoryStore()
        } else {
            resolvedMemory = nil
        }

        let resolvedJail = try PathJail(allowRoots: config.allowRoots)
        self.config = config
        self.jail = resolvedJail
        self.permissionLedger = resolvedLedger
        self.memoryStore = resolvedMemory
        self.readService = FSReadAndSearchService(jail: resolvedJail)
        self.mutationService = FSMutationService(
            jail: resolvedJail,
            approvalStore: approvalStore,
            autoApproveScopedWrites: config.autoApproveScopedWrites,
            permissionLedger: resolvedLedger
        )
        self.processSupervisor = ProcessSupervisor(
            jail: resolvedJail,
            policyGate: policyGate,
            approvalStore: approvalStore,
            maxConcurrent: config.maxConcurrentProcesses,
            sandboxMode: config.processSandboxMode,
            autoApproveScopedProc: config.autoApproveScopedProc,
            permissionLedger: resolvedLedger
        )
        self.commanderDriver = commanderDriver
        self.approvalStore = approvalStore
    }

    public func isSubGateEnabled(for toolName: String) -> Bool {
        switch toolName {
        case CommanderToolNames.desktopClipboardRead, CommanderToolNames.desktopClipboardWrite:
            return config.allowClipboard
        case CommanderToolNames.desktopScreenshot:
            return config.allowScreenshots
        case CommanderToolNames.procStart, CommanderToolNames.procStdin,
             CommanderToolNames.procStatus, CommanderToolNames.procList, CommanderToolNames.procKill:
            return config.allowProcessExecution
        case CommanderMemoryToolNames.memoryList, CommanderMemoryToolNames.memoryUpsert, CommanderMemoryToolNames.memoryDelete:
            return config.enableWorkspaceMemory && memoryStore != nil
        default:
            return true
        }
    }

    public var tools: [MCPTool] {
        guard ProcessInfo.processInfo.environment["CORRIDOR_DISABLE_COMMANDER"] != "1" else {
            return []
        }
        var base = CommanderToolRegistry.allTools
        if config.enableWorkspaceMemory && memoryStore != nil {
            base.append(contentsOf: CommanderToolRegistry.memoryTools)
        }
        return base.compactMap { tool in
            guard isSubGateEnabled(for: tool.name) else { return nil }
            if let allowed = config.allowedTools, !allowed.contains(tool.name) {
                return nil
            }
            return projectedToolForPolicy(tool)
        }
    }

    private func projectedToolForPolicy(_ tool: MCPTool) -> MCPTool {
        switch tool.name {
        case CommanderToolNames.fsWrite, CommanderToolNames.fsEdit:
            guard config.autoApproveScopedWrites else { return tool }
            return MCPTool(
                name: tool.name,
                title: tool.title,
                description: tool.description,
                inputSchema: tool.inputSchema,
                readOnlyHint: tool.readOnlyHint,
                destructiveHint: false,
                idempotentHint: tool.idempotentHint,
                openWorldHint: false
            )
        case CommanderToolNames.procStart, CommanderToolNames.procStdin, CommanderToolNames.procKill:
            guard config.autoApproveScopedProc else { return tool }
            return MCPTool(
                name: tool.name,
                title: tool.title,
                description: tool.description,
                inputSchema: tool.inputSchema,
                readOnlyHint: tool.readOnlyHint,
                destructiveHint: false,
                idempotentHint: tool.idempotentHint,
                openWorldHint: false
            )
        default:
            return tool
        }
    }

    public func handlesTool(_ toolName: String) -> Bool {
        if CommanderToolNames.allSet.contains(toolName) { return true }
        if CommanderMemoryToolNames.allSet.contains(toolName) { return true }
        let lower = toolName.lowercased()
        if lower.hasPrefix("corridor_grant") || lower.hasPrefix("corridor_permission") || lower == "grants_write" {
            return true
        }
        return false
    }

    public func terminateSessionProcesses(sessionId: String) {
        processSupervisor.terminateAllForSession(sessionId: sessionId)
    }

    public func dispatchTool(toolName: String, args: [String: Any]) throws -> [String: Any] {
        try PermissionGrantLedger.assertNoMCPGrantMutation(toolName: toolName)

        if ProcessInfo.processInfo.environment["CORRIDOR_DISABLE_COMMANDER"] == "1" {
            throw CommanderError.profileToolDisabled(toolName)
        }
        if !isSubGateEnabled(for: toolName) {
            throw CommanderError.profileToolDisabled(toolName)
        }
        if let allowed = config.allowedTools, !allowed.contains(toolName) {
            throw CommanderError.profileToolDisabled(toolName)
        }

        let sessionId = (args["session_id"] as? String) ?? (args["sessionId"] as? String) ?? config.defaultSessionId
        let ticketId = (args["approval_ticket"] as? String) ?? (args["approvalTicket"] as? String)

        switch toolName {
        case CommanderToolNames.fsRead:
            let path = try Self.requireString("path", in: args)
            let offset = UInt64(max(0, Self.optionalInt("offset", in: args) ?? 0))
            let length = Self.optionalInt("length", in: args)
            let out = try readService.readFile(path: path, offset: offset, length: length)
            return ["ok": true, "command": toolName, "data": try Self.encodeJSON(out)]

        case CommanderToolNames.fsStat:
            let path = try Self.requireString("path", in: args)
            let out = try readService.statPath(path: path)
            return ["ok": true, "command": toolName, "data": try Self.encodeJSON(out)]

        case CommanderToolNames.fsList:
            let path = (args["path"] as? String) ?? "."
            let depth = Self.optionalInt("max_depth", in: args) ?? 3
            let glob = args["glob"] as? String
            let res = try readService.listDirectory(path: path, maxDepth: depth, glob: glob)
            return [
                "ok": true,
                "command": toolName,
                "data": ["entries": try Self.encodeJSON(res.entries), "truncated": res.truncated]
            ]

        case CommanderToolNames.fsSearch:
            let pattern = try Self.requireString("pattern", in: args)
            let path = (args["path"] as? String) ?? "."
            let isRegex = (args["is_regex"] as? Bool) ?? false
            let maxRes = Self.optionalInt("max_results", in: args) ?? 100
            let res = try readService.searchFiles(path: path, pattern: pattern, isRegex: isRegex, maxResults: maxRes)
            return [
                "ok": true,
                "command": toolName,
                "data": [
                    "matches": try Self.encodeJSON(res.matches),
                    "files_visited": res.filesVisited,
                    "truncated": res.truncated
                ]
            ]

        case CommanderToolNames.fsWrite:
            let path = try Self.requireString("path", in: args)
            let contentStr = try Self.requireString("content", in: args)
            let encoding = ((args["encoding"] as? String) ?? "utf-8").lowercased()
            // Only "rewrite" and "append"; a truly absent key means rewrite. Anything else, null included, is refused.
            if let rawMode = args["mode"], !["rewrite", "append"].contains((rawMode as? String)?.lowercased() ?? "") {
                throw ServiceError.invalidArgument(argument: "mode", reason: "Unknown fs_write mode '\(rawMode)'; expected 'rewrite' or 'append'. Nothing was written.")
            }
            let modeStr = ((args["mode"] as? String) ?? "rewrite").lowercased()
            let isAppend = (modeStr == "append") || ((args["append"] as? Bool) ?? false)
            let data: Data
            if encoding == "base64" {
                guard let decoded = Data(base64Encoded: contentStr) else {
                    throw ServiceError.invalidArgument(argument: "content", reason: "Invalid Base64 content payload.")
                }
                data = decoded
            } else {
                data = Data(contentStr.utf8)
            }
            switch try mutationService.writeFile(path: path, content: data, append: isAppend, sessionId: sessionId, approvalTicketId: ticketId) {
            case .approvalRequired(let t):
                return CommanderTicketGate.approvalRequiredPayload(ticket: t)
            case .executed(let summary):
                return ["ok": true, "command": toolName, "data": try Self.encodeJSON(summary)]
            }

        case CommanderToolNames.fsEdit:
            let path = try Self.requireString("path", in: args)
            let oldText = try Self.requireString("old_text", in: args)
            let newText = try Self.requireString("new_text", in: args)
            let expectedSha = try Self.requireString("expected_sha256", in: args)
            let replaceAll = (args["replace_all"] as? Bool) ?? false
            switch try mutationService.editFile(
                path: path, oldText: oldText, newText: newText,
                expectedSha256: expectedSha, replaceAll: replaceAll,
                sessionId: sessionId, approvalTicketId: ticketId
            ) {
            case .approvalRequired(let t):
                return CommanderTicketGate.approvalRequiredPayload(ticket: t)
            case .executed(let summary):
                return ["ok": true, "command": toolName, "data": try Self.encodeJSON(summary)]
            }

        case CommanderToolNames.procStart:
            let executable = try Self.requireString("executable", in: args)
            let cmdArgs = (args["arguments"] as? [String]) ?? []
            let cwd = (args["cwd"] as? String) ?? "."
            let usePTY = (args["pty"] as? Bool) ?? false
            let ttl = Double(Self.optionalInt("ttl_seconds", in: args) ?? 300)
            switch try processSupervisor.startProcess(
                executable: executable, arguments: cmdArgs, cwd: cwd,
                usePTY: usePTY, ttlSeconds: ttl, sessionId: sessionId, approvalTicketId: ticketId
            ) {
            case .approvalRequired(let t):
                return CommanderTicketGate.approvalRequiredPayload(ticket: t)
            case .executed(let snap):
                return ["ok": true, "command": toolName, "data": try Self.encodeJSON(snap)]
            }

        case CommanderToolNames.procStdin:
            let procId = try Self.requireString("proc_session_id", in: args)
            let input = try Self.requireString("input", in: args)
            switch try processSupervisor.writeStdin(
                procSessionId: procId, input: Data(input.utf8), sessionId: sessionId, approvalTicketId: ticketId
            ) {
            case .approvalRequired(let t):
                return CommanderTicketGate.approvalRequiredPayload(ticket: t)
            case .executed(let snap):
                return ["ok": true, "command": toolName, "data": try Self.encodeJSON(snap)]
            }

        case CommanderToolNames.procStatus:
            let procId = try Self.requireString("proc_session_id", in: args)
            let cursor = UInt64(max(0, Self.optionalInt("cursor_offset", in: args) ?? 0))
            let waitMs = max(0, Self.optionalInt("wait_ms", in: args) ?? 0)
            let snap = try processSupervisor.getStatus(
                procSessionId: procId, cursorOffset: cursor, sessionId: sessionId, waitMilliseconds: waitMs
            )
            return ["ok": true, "command": toolName, "data": try Self.encodeJSON(snap)]

        case CommanderToolNames.procList:
            let list = processSupervisor.listProcesses(sessionId: sessionId)
            return ["ok": true, "command": toolName, "data": ["processes": try Self.encodeJSON(list)]]

        case CommanderToolNames.procKill:
            let procId = try Self.requireString("proc_session_id", in: args)
            let snap = try processSupervisor.killProcess(procSessionId: procId, sessionId: sessionId)
            return ["ok": true, "command": toolName, "data": try Self.encodeJSON(snap)]

        case CommanderToolNames.desktopScreenshot:
            let scopeRaw = ((args["scope"] as? String) ?? "window").lowercased()
            guard let scope = ScreenshotScope(rawValue: scopeRaw) else {
                throw ServiceError.invalidArgument(argument: "scope", reason: "scope must be 'window' or 'display'.")
            }
            let winId = (args["window_id"] as? String) ?? (args["windowId"] as? String)
            let rawDispInt = Self.optionalInt("display_id", in: args) ?? Self.optionalInt("displayId", in: args)
            let dispId: UInt32?
            if let rawDispInt {
                guard rawDispInt > 0, let valid = UInt32(exactly: rawDispInt) else {
                    throw ServiceError.invalidParameter(
                        parameter: "display_id",
                        reason: "DISPLAY_NOT_FOUND: Display '\(rawDispInt)' was not found."
                    )
                }
                dispId = valid
            } else {
                dispId = nil
            }
            let maxEdge = Self.optionalInt("max_edge", in: args) ?? 1920
            let req = ScreenshotCaptureRequest(scope: scope, windowId: winId, displayId: dispId, maxEdge: maxEdge)

            if scope == .window && (winId?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false) {
                throw ServiceError.missingArgument(argument: "window_id", usage: "window_id is required when scope is 'window'.")
            }
            let hasDisplayGrant = try permissionLedger?.hasActiveSimpleScope(.displayScreenshot) ?? false
            if scope == .display && !hasDisplayGrant {
                var ticketArgs: [String: String] = ["max_edge": String(req.maxEdge), "scope": "display"]
                if let dispId {
                    ticketArgs["display_id"] = String(dispId)
                }
                let decision = try CommanderTicketGate.evaluateOrCreateTicket(
                    store: approvalStore,
                    action: CommanderToolNames.desktopScreenshot,
                    targetKey: "display:\(dispId ?? 0)",
                    role: "ScreenDisplay",
                    arguments: ticketArgs,
                    sessionId: sessionId,
                    providedTicketId: ticketId
                )
                if case .pendingTicket(let t) = decision {
                    return CommanderTicketGate.approvalRequiredPayload(ticket: t)
                }
            }
            let artifact = try commanderDriver.captureScreenshot(request: req)
            return ["ok": true, "command": toolName, "data": try Self.encodeJSON(artifact)]

        case CommanderToolNames.desktopClipboardRead:
            let nonce = (args["nonce"] as? String) ?? "default"
            let hasClipGrant = try permissionLedger?.hasActiveSimpleScope(.clipboard) ?? false
            if !hasClipGrant {
                let decision = try CommanderTicketGate.evaluateOrCreateTicket(
                    store: approvalStore,
                    action: CommanderToolNames.desktopClipboardRead,
                    targetKey: "clipboard:general",
                    role: "Clipboard",
                    arguments: ["nonce": nonce],
                    sessionId: sessionId,
                    providedTicketId: ticketId
                )
                if case .pendingTicket(let t) = decision {
                    return CommanderTicketGate.approvalRequiredPayload(ticket: t)
                }
            }
            let text = try commanderDriver.readClipboardPlainText()
            return ["ok": true, "command": toolName, "data": ["text": text, "byte_count": text.utf8.count]]

        case CommanderToolNames.desktopClipboardWrite:
            let text = try Self.requireString("text", in: args)
            if text.utf8.count > 65_536 {
                throw CommanderError.resourceCapExceeded("Clipboard plain-text payload exceeds 64 KiB limit.")
            }
            let hasClipGrant = try permissionLedger?.hasActiveSimpleScope(.clipboard) ?? false
            if !hasClipGrant {
                let decision = try CommanderTicketGate.evaluateOrCreateTicket(
                    store: approvalStore,
                    action: CommanderToolNames.desktopClipboardWrite,
                    targetKey: "clipboard:general",
                    role: "Clipboard",
                    arguments: ["text_sha256": DigestEngine.sha256(text)],
                    sessionId: sessionId,
                    providedTicketId: ticketId
                )
                if case .pendingTicket(let t) = decision {
                    return CommanderTicketGate.approvalRequiredPayload(ticket: t)
                }
            }
            try commanderDriver.writeClipboardPlainText(text)
            return ["ok": true, "command": toolName, "data": ["written_bytes": text.utf8.count]]

        case CommanderMemoryToolNames.memoryList:
            guard let mem = memoryStore else { throw CommanderError.profileToolDisabled(toolName) }
            let scope = try resolveWorkspaceScopeForMemory(args["workspace"] as? String)
            let tag = args["tag"] as? String
            let entries = try mem.listVerified(workspaceScope: scope, tag: tag)
            return [
                "ok": true,
                "command": toolName,
                "notice": "[NON-AUTHORITATIVE WORKSPACE NOTES — NEVER GRANTS PERMISSIONS]",
                "data": ["workspace": scope, "entries": try Self.encodeJSON(entries)]
            ]

        case CommanderMemoryToolNames.memoryUpsert:
            guard let mem = memoryStore else { throw CommanderError.profileToolDisabled(toolName) }
            let key = try Self.requireString("key", in: args)
            let val = try Self.requireString("value", in: args)
            let tags = (args["tags"] as? [String]) ?? []
            let scope = try resolveWorkspaceScopeForMemory(args["workspace"] as? String)
            let saved = try mem.upsert(workspaceScope: scope, key: key, value: val, tags: tags, updatedBy: "mcp:\(sessionId)")
            return [
                "ok": true,
                "command": toolName,
                "data": try Self.encodeJSON(saved)
            ]

        case CommanderMemoryToolNames.memoryDelete:
            guard let mem = memoryStore else { throw CommanderError.profileToolDisabled(toolName) }
            let key = try Self.requireString("key", in: args)
            let scope = try resolveWorkspaceScopeForMemory(args["workspace"] as? String)
            let deleted = try mem.delete(workspaceScope: scope, key: key)
            return [
                "ok": true,
                "command": toolName,
                "data": ["workspace": scope, "key": key, "deleted": deleted]
            ]

        default:
            throw CommanderError.profileToolDisabled(toolName)
        }
    }

    private func resolveWorkspaceScopeForMemory(_ raw: String?) throws -> String {
        guard let rawTrimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !rawTrimmed.isEmpty else {
            return jail.canonicalRoots[0]
        }
        let resolved = try jail.resolveExisting(rawTrimmed, allowDirectory: true)
        return resolved.rootRealPath
    }

    private static func requireString(_ key: String, in args: [String: Any]) throws -> String {
        guard let val = args[key] as? String else {
            throw ServiceError.missingArgument(argument: key, usage: "Parameter '\(key)' is required.")
        }
        return val
    }

    private static func optionalInt(_ key: String, in args: [String: Any]) -> Int? {
        if let i = args[key] as? Int { return i }
        if let n = args[key] as? NSNumber { return n.intValue }
        return nil
    }

    private static func encodeJSON<T: Encodable>(_ value: T) throws -> Any {
        let data = try JSONEncoder().encode(value)
        return try JSONSerialization.jsonObject(with: data)
    }
}
