import Darwin
import Foundation

// MARK: - Standard CLI Exit Codes

public enum CLIExitCode: Int32, Sendable {
    case success = 0            // Success: action confirmed or data retrieved
    case internalError = 1      // Unexpected internal error, execution failure, or replay rejection
    case invalidArguments = 2   // Invalid arguments, usage error, or syntax error
    case notFound = 3           // Target element, window, app, or ticket not found / unverified
    case permissionsMissing = 4 // Accessibility permission not granted
    case approvalRequired = 5   // Action paused pending human approval (prints ticket ID)
}

// MARK: - Parsed Command Hierarchy

public enum CLICommand: Equatable {
    case status
    case doctor
    case permissions(prompt: Bool)
    case listApps
    case listWindows
    case snapshot(app: String, maxDepth: Int?, skeleton: Bool, windowId: String?, session: String?)
    case click(refId: String, headed: Bool, approvalTicket: String?, session: String?)
    case type(refId: String, text: String, clear: Bool, approvalTicket: String?, session: String?)
    case setValue(refId: String, value: String, approvalTicket: String?, session: String?)
    case press(combo: String, app: String, windowId: String?, approvalTicket: String?)
    case focus(refId: String, approvalTicket: String?, session: String?)
    case auditVerify
    case cleanup

    public static func focus(refId: String, session: String?) -> CLICommand {
        .focus(refId: refId, approvalTicket: nil, session: session)
    }
    case approve(ticketId: String, approvedBy: String?)
    case reject(ticketId: String, reason: String?, rejectedBy: String?)
    case ticket(ticketId: String)
    case diff(app: String, session: String?)
    case find(app: String, role: String?, text: String?, value: String?, identifier: String?, limit: Int?, session: String?)
    case verify(refId: String, expectedRole: String?, expectedValue: String?, expectedDesc: String?, session: String?)
    case takeover(session: String, operatorId: String?, reason: String?)
    case releaseTakeover(session: String, checkpoint: String?)
    case sessionStatus(session: String)
    case mcp
    case help
    case version
}

// MARK: - CLI Errors

public enum CLIError: Error, LocalizedError, Equatable {
    case missingRequiredArgument(arg: String)
    case unknownCommand(String)

    public var errorDescription: String? {
        switch self {
        case .missingRequiredArgument(let arg):
            return "Missing required argument: \(arg)"
        case .unknownCommand(let cmd):
            return "Unknown command: '\(cmd)'. Run with --help for usage."
        }
    }
}

// MARK: - CLI Output Data Models

public struct CLIStatusData: Codable, Sendable, Equatable {
    public let accessibility: String
    public let platform: String
    public let osVersion: String
    public let architecture: String
    public let isTrusted: Bool
}

public struct CLIDoctorData: Codable, Sendable, Equatable {
    public let binaryPath: String
    public let accessibility: String
    public let isTrusted: Bool
}

public struct CLIPermissionsData: Codable, Sendable, Equatable {
    public let accessibility: String
    public let isGranted: Bool
    public let canPrompt: Bool
    public let guidance: String
}

public struct CLIApproveData: Codable, Sendable, Equatable {
    public let ticketId: String
    public let status: String
}

public struct CLIRejectData: Codable, Sendable, Equatable {
    public let ticketId: String
    public let status: String
    public let reason: String
}

public struct CLIAuditVerifyData: Codable, Sendable, Equatable {
    public let isValid: Bool
    public let eventCount: Int
    public let error: String?
}

extension CLIRunner {
    // MARK: - I/O Stream Framing

    internal func printJSONEnvelope<T: Codable>(command: String, data: T) {
        let envelope = CommandEnvelope(ok: true, command: command, data: data)
        if let encoded = try? encoder.encode(envelope), let str = String(data: encoded, encoding: .utf8) {
            stdoutWriter(str)
        }
    }

    internal func printApprovalRequired(ticket: ApprovalTicket) {
        let payload: [String: Any] = [
            "ok": false,
            "status": "approval_required",
            "ticketId": ticket.ticketId,
            "ticket_id": ticket.ticketId,
            "action": ticket.action,
            "targetDigest": ticket.targetDigest,
            "target_digest": ticket.targetDigest,
            "argumentsDigest": ticket.argumentsDigest,
            "arguments_digest": ticket.argumentsDigest,
            "refId": ticket.refId,
            "ref_id": ticket.refId,
            "role": ticket.locator.role,
            "expiresAt": ticket.expiresAt,
            "expires_at": ticket.expiresAt,
            "instructions": CorridorIdentity.approveInstruction(ticketId: ticket.ticketId)
        ]
        if let encoded = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys, .prettyPrinted]),
           let str = String(data: encoded, encoding: .utf8) {
            stdoutWriter(str)
        }
    }

    internal func printJSONError(code: String, message: String, exitCode: CLIExitCode) {
        let normalizedCode = (code == "APP_NOT_FOUND") ? "NOT_FOUND" : code
        let payload: [String: Any] = [
            "ok": false,
            "code": normalizedCode,
            "error_code": code,
            "message": message,
            "error": message,
            "exit_code": exitCode.rawValue,
            "exitCode": exitCode.rawValue
        ]
        if let encoded = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys, .prettyPrinted]),
           let str = String(data: encoded, encoding: .utf8) {
            stdoutWriter(str)
        }
    }

    internal static func sanitizeTerminalOutput(_ text: String) -> String {
        guard CorridorIdentity.isNoColorEnabled, text.contains("\u{1B}[") else {
            return text
        }
        guard let regex = try? NSRegularExpression(pattern: "\\x1B\\[[0-9;]*[A-Za-z]") else {
            return text
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
    }

    internal func logInfo(_ msg: String) {
        stderrWriter(Self.sanitizeTerminalOutput("[INFO] \(msg)"))
    }

    internal func logWarn(_ msg: String) {
        stderrWriter(Self.sanitizeTerminalOutput("[WARN] \(msg)"))
    }

    internal func logError(_ msg: String) {
        stderrWriter(Self.sanitizeTerminalOutput("[ERROR] \(msg)"))
    }

    // MARK: - Argument Parsing Implementation

    internal func parseCommand(_ tokens: [String], defaultSession: String) throws -> CLICommand {
        if tokens.contains("--help") || tokens.contains("-h") {
            return .help
        }
        guard let verb = tokens.first else {
            return .help
        }
        var args = Array(tokens.dropFirst())

        switch verb {
        case "status":
            return .status

        case "doctor":
            return .doctor

        case "permissions":
            let prompt = extractFlag(args: &args, flag: "--prompt", short: nil)
            return .permissions(prompt: prompt)

        case "list-apps":
            return .listApps

        case "list-windows":
            return .listWindows

        case "snapshot":
            guard let app = extractOption(args: &args, option: "--app", short: "-a") ?? extractPositional(args: &args) else {
                throw CLIError.missingRequiredArgument(arg: "--app <Name|PID|bundleId>")
            }
            let depth = extractOption(args: &args, option: "--depth", short: "-d").flatMap(Int.init)
                ?? extractOption(args: &args, option: "--max-depth", short: nil).flatMap(Int.init)
            let skeleton = extractFlag(args: &args, flag: "--skeleton", short: "-s")
                || extractFlag(args: &args, flag: "--interactive-only", short: nil)
            let winId = extractOption(args: &args, option: "--window", short: "-w")
            let session = extractOption(args: &args, option: "--session", short: "-s")
                ?? extractOption(args: &args, option: "--session-id", short: nil)
                ?? defaultSession
            return .snapshot(app: app, maxDepth: depth, skeleton: skeleton, windowId: winId, session: session)

        case "click":
            guard let refId = extractOption(args: &args, option: "--ref", short: "-r") ?? extractPositional(args: &args) else {
                throw CLIError.missingRequiredArgument(arg: "<refId>")
            }
            let headed = extractFlag(args: &args, flag: "--headed", short: nil)
            let ticket = extractOption(args: &args, option: "--approval-ticket", short: "-t")
            let session = extractOption(args: &args, option: "--session", short: "-s")
                ?? extractOption(args: &args, option: "--session-id", short: nil)
                ?? defaultSession
            return .click(refId: refId, headed: headed, approvalTicket: ticket, session: session)

        case "type":
            let refIdOpt = extractOption(args: &args, option: "--ref", short: "-r")
            let textOpt = extractOption(args: &args, option: "--text", short: nil)
            let clear = extractFlag(args: &args, flag: "--clear", short: nil)
            let ticket = extractOption(args: &args, option: "--approval-ticket", short: "-t")
            let session = extractOption(args: &args, option: "--session", short: "-s")
                ?? extractOption(args: &args, option: "--session-id", short: nil)
                ?? defaultSession
            let refId: String
            if let r = refIdOpt {
                refId = r
            } else if let p = extractPositional(args: &args) {
                refId = p
            } else {
                throw CLIError.missingRequiredArgument(arg: "<refId>")
            }
            let text: String
            if let t = textOpt {
                text = t
            } else {
                let textTokens = args.filter { !$0.hasPrefix("-") }
                guard !textTokens.isEmpty else {
                    throw CLIError.missingRequiredArgument(arg: "<text>")
                }
                text = textTokens.joined(separator: " ")
            }
            return .type(refId: refId, text: text, clear: clear, approvalTicket: ticket, session: session)

        case "set-value":
            let refIdOpt = extractOption(args: &args, option: "--ref", short: "-r")
            let valOpt = extractOption(args: &args, option: "--value", short: "-v")
            let ticket = extractOption(args: &args, option: "--approval-ticket", short: "-t")
            let session = extractOption(args: &args, option: "--session", short: "-s")
                ?? extractOption(args: &args, option: "--session-id", short: nil)
                ?? defaultSession
            let refId: String
            if let r = refIdOpt {
                refId = r
            } else if let p = extractPositional(args: &args) {
                refId = p
            } else {
                throw CLIError.missingRequiredArgument(arg: "<refId>")
            }
            let value: String
            if let v = valOpt {
                value = v
            } else {
                let valTokens = args.filter { !$0.hasPrefix("-") }
                guard !valTokens.isEmpty else {
                    throw CLIError.missingRequiredArgument(arg: "<value>")
                }
                value = valTokens.joined(separator: " ")
            }
            return .setValue(refId: refId, value: value, approvalTicket: ticket, session: session)

        case "press":
            guard let combo = extractPositional(args: &args) else {
                throw CLIError.missingRequiredArgument(arg: "<combo>")
            }
            guard let app = extractOption(args: &args, option: "--app", short: "-a") else {
                throw CLIError.missingRequiredArgument(arg: "--app <Name|PID|bundleId> (keyboard targeting requires explicit app bound)")
            }
            let windowId = extractOption(args: &args, option: "--window", short: "-w")
            let ticket = extractOption(args: &args, option: "--approval-ticket", short: "-t")
            return .press(combo: combo, app: app, windowId: windowId, approvalTicket: ticket)

        case "focus":
            guard let refId = extractOption(args: &args, option: "--ref", short: "-r") ?? extractPositional(args: &args) else {
                throw CLIError.missingRequiredArgument(arg: "<refId>")
            }
            let ticket = extractOption(args: &args, option: "--approval-ticket", short: "-t")
            let session = extractOption(args: &args, option: "--session", short: "-s")
                ?? extractOption(args: &args, option: "--session-id", short: nil)
                ?? defaultSession
            return .focus(refId: refId, approvalTicket: ticket, session: session)

        case "approve":
            guard let ticketId = extractPositional(args: &args) else {
                throw CLIError.missingRequiredArgument(arg: "<ticketId>")
            }
            let by = extractOption(args: &args, option: "--by", short: "-b")
            return .approve(ticketId: ticketId, approvedBy: by)

        case "reject":
            guard let ticketId = extractPositional(args: &args) else {
                throw CLIError.missingRequiredArgument(arg: "<ticketId>")
            }
            let reason = extractOption(args: &args, option: "--reason", short: "-r")
            let by = extractOption(args: &args, option: "--by", short: "-b")
            return .reject(ticketId: ticketId, reason: reason, rejectedBy: by)

        case "ticket":
            guard let ticketId = extractPositional(args: &args) else {
                throw CLIError.missingRequiredArgument(arg: "<ticketId>")
            }
            return .ticket(ticketId: ticketId)

        case "diff":
            guard let app = extractOption(args: &args, option: "--app", short: "-a") ?? extractPositional(args: &args) else {
                throw CLIError.missingRequiredArgument(arg: "--app <Name|PID|bundleId>")
            }
            let session = extractOption(args: &args, option: "--session", short: "-s") ?? defaultSession
            return .diff(app: app, session: session)

        case "find":
            guard let app = extractOption(args: &args, option: "--app", short: "-a") ?? extractPositional(args: &args) else {
                throw CLIError.missingRequiredArgument(arg: "--app <Name|PID|bundleId>")
            }
            let role = extractOption(args: &args, option: "--role", short: "-r")
            let text = extractOption(args: &args, option: "--text", short: "-t")
            let value = extractOption(args: &args, option: "--value", short: "-v")
            let identifier = extractOption(args: &args, option: "--id", short: "-i")
            let limit = extractOption(args: &args, option: "--limit", short: "-l").flatMap(Int.init)
            let session = extractOption(args: &args, option: "--session", short: "-s") ?? defaultSession
            return .find(app: app, role: role, text: text, value: value, identifier: identifier, limit: limit, session: session)

        case "verify":
            guard let refId = extractOption(args: &args, option: "--ref", short: "-r") ?? extractPositional(args: &args) else {
                throw CLIError.missingRequiredArgument(arg: "<refId>")
            }
            let expectedRole = extractOption(args: &args, option: "--expected-role", short: nil)
            let expectedValue = extractOption(args: &args, option: "--expected-value", short: nil)
            let expectedDesc = extractOption(args: &args, option: "--expected-desc", short: nil)
            let session = extractOption(args: &args, option: "--session", short: "-s") ?? defaultSession
            return .verify(refId: refId, expectedRole: expectedRole, expectedValue: expectedValue, expectedDesc: expectedDesc, session: session)

        case "takeover":
            let session = extractOption(args: &args, option: "--session", short: "-s") ?? defaultSession
            let opId = extractOption(args: &args, option: "--by", short: "-b")
            let reason = extractOption(args: &args, option: "--reason", short: "-r")
            return .takeover(session: session, operatorId: opId, reason: reason)

        case "release-takeover":
            let session = extractOption(args: &args, option: "--session", short: "-s") ?? defaultSession
            let cp = extractOption(args: &args, option: "--checkpoint", short: "-c")
            return .releaseTakeover(session: session, checkpoint: cp)

        case "session-status":
            let session = extractOption(args: &args, option: "--session", short: "-s") ?? defaultSession
            return .sessionStatus(session: session)

        case "audit-verify":
            return .auditVerify

        case "cleanup":
            return .cleanup

        case "mcp":
            return .mcp

        case "--help", "-h", "help":
            return .help

        case "--version", "-v", "version":
            return .version

        default:
            throw CLIError.unknownCommand(verb)
        }
    }

    private func extractFlag(args: inout [String], flag: String, short: String?) -> Bool {
        if let idx = args.firstIndex(where: { $0 == flag || (short != nil && $0 == short) }) {
            args.remove(at: idx)
            return true
        }
        return false
    }

    private func extractOption(args: inout [String], option: String, short: String?) -> String? {
        var idx = 0
        while idx < args.count {
            let item = args[idx]
            if item == option || (short != nil && item == short) {
                if idx + 1 < args.count {
                    args.remove(at: idx)
                    return args.remove(at: idx)
                }
            } else if item.hasPrefix("\(option)=") {
                let val = String(item.dropFirst("\(option)=".count))
                args.remove(at: idx)
                return val
            } else if let s = short, item.hasPrefix("\(s)=") {
                let val = String(item.dropFirst("\(s)=".count))
                args.remove(at: idx)
                return val
            }
            idx += 1
        }
        return nil
    }

    private func extractPositional(args: inout [String]) -> String? {
        if let idx = args.firstIndex(where: { !$0.hasPrefix("-") }) {
            return args.remove(at: idx)
        }
        return nil
    }

    internal func currentBinaryPath() -> String {
        var size = UInt32(PATH_MAX)
        var buffer = [CChar](repeating: 0, count: Int(size))
        let initial = buffer.withUnsafeMutableBufferPointer { ptr -> Int32 in
            _NSGetExecutablePath(ptr.baseAddress, &size)
        }
        if initial != 0 {
            buffer = [CChar](repeating: 0, count: Int(size))
            _ = buffer.withUnsafeMutableBufferPointer { ptr -> Int32 in
                _NSGetExecutablePath(ptr.baseAddress, &size)
            }
        }
        let raw = String(cString: buffer)
        guard let resolved = realpath(raw, nil) else {
            return URL(fileURLWithPath: raw).resolvingSymlinksInPath().path
        }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    internal func printHelp() {
        let helpText = """
        \(CorridorIdentity.handshake)
        \(CorridorIdentity.displayName): free local Mac accessibility tool and MCP server

        Package: \(CorridorIdentity.packageId)
        Command: \(CorridorIdentity.command)
        App id: \(CorridorIdentity.appId)
        Page: \(CorridorIdentity.page)

        mcp starts with no account and no broker file. Typing is on for that launch.
        Click, type, set-value, press, and focus still require a human approval ticket.
        MCP tools cannot approve tickets. A person approves in the dashboard or with \(CorridorIdentity.command) approve.
        Any program with shell access as this Mac user can do what that user can, so do not
        give agents unsupervised shell access if approvals matter. Destructive shortcuts stay blocked.
        LACONIQ_MCP_BROKER_CONTEXT is optional. If it is set and the file is invalid, startup fails.
        Tickets and element locators stay valid for 15 minutes.

        USAGE:
          \(CorridorIdentity.command) <command> [options]

        COMMANDS:
          up [--workspace <dir>] [options]          One-command setup: workspace grant, AI app configs, dashboard
          down                                      Stop the local Permissions Dashboard that up started
          status                                    Show platform and whether accessibility control is trusted
          doctor                                    Report this binary path and Accessibility trust
          permissions [--prompt]                    Check accessibility control, or ask macOS to prompt
          list-apps                                 List running applications that have a name
          list-windows                              List on-screen windows with title, PID, and bounds
          snapshot --app <Name> [options]           Capture an accessibility tree and store @ref IDs
          click <refId> [options]                   Press an element with AXPress or AXConfirm
          type <refId> <text> [options]             Type text. Typing is on for mcp; other commands need --enable-keyboard
          set-value <refId> <value> [options]       Set an accessibility value without keystrokes
          press <combo> --app <Name> [options]      Send a key combo to one named application
          focus <refId> [options]                   Set the accessibility focused attribute
          approve <ticketId>                        Approve a pending ticket. A person runs this
          reject <ticketId> [--reason <text>]       Reject a pending ticket so it cannot be used
          ticket <ticketId>                         Read ticket status and digests. Typed text is omitted
          diff --app <Name>                         Compare a new snapshot with the previous one
          find --app <Name> [options]               Return elements that match every filter that is set
          verify <refId> [options]                  Compare a stored locator with the live element
          takeover [--session <id>] [--by <name>]   Pause mutating actions until a person releases takeover
          release-takeover [--session <id>]         Resume mutating actions after takeover
          session-status [--session <id>]           Read the session control state and lock holder
          audit-verify                              Verify the SHA-256 hash chain of audit.jsonl
          cleanup                                   Purge expired approval tickets and session locators
          handover [--grant|--revoke-grant|--status] Manage bounded shared-desktop handover consent
          setup-agents [--allow-root <dir>] [...]   Configure MCP entries for Claude, Gemini, Codex, Cursor, AGY
          permissions list|grant|revoke|revoke-all  Manage time-boxed workspace grants (a person runs this)
          memory list|set|delete                    Manage opt-in workspace setup notes
          version                                   Print version and handshake
          mcp                                       Launch the MCP server. Typing is on. Handshake: \(CorridorIdentity.handshake)

        GLOBAL OPTIONS:
          --mock                                    Run against the in-memory mock driver
          --mcp                                     Launch the MCP server. Typing is on
          --profile <accessibility|commander>       Capability profile (default: accessibility)
          --allow-root <dir>                        Allowed directory jail (required for --profile commander)
          --enable-keyboard, --allow-physical-keyboard, -k
                                                    Turn typing on. mcp already does this
          --session <id>, -s <id>                   Session namespace (default: "default")
          --format json                             Structured output format (default: json)
          --help, -h                                Print this help message
          --version, -v                             Print version and handshake (\(CorridorIdentity.handshake))

        DOCUMENTED EXIT CODES:
          0: Success (action confirmed or data retrieved)
          1: Internal error, execution failure, or replay rejection
          2: Invalid arguments / usage error / syntax error
          3: Target element, window, app, or ticket not found
          4: Missing OS permissions (Accessibility permission not granted)
          5: Approval required (action paused pending human approval)
        """
        stderrWriter(helpText)
    }
}
