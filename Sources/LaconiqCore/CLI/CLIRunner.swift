import Darwin
import Foundation

// MARK: - CLI Runner

public final class CLIRunner: @unchecked Sendable {
    public var stdoutWriter: (String) -> Void
    public var stderrWriter: (String) -> Void
    public var driverOverride: PlatformAccessibilityDriver?
    public var serviceOverride: DesktopServiceProtocol?
    internal let encoder: JSONEncoder

    public init(
        driver: PlatformAccessibilityDriver? = nil,
        service: DesktopServiceProtocol? = nil,
        stdoutWriter: @escaping (String) -> Void = { print($0) },
        stderrWriter: @escaping (String) -> Void = { msg in
            if let data = (msg + "\n").data(using: .utf8) {
                FileHandle.standardError.write(data)
            }
        }
    ) {
        self.driverOverride = driver
        self.serviceOverride = service
        self.stdoutWriter = stdoutWriter
        self.stderrWriter = stderrWriter
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder = enc
    }

    public func execute(arguments: [String]) -> Int32 {
        let rawArgs = Array(arguments.dropFirst()) // drop binary name
        guard !rawArgs.isEmpty else {
            printHelp()
            return CLIExitCode.invalidArguments.rawValue
        }

        // 1. Token scan for global options and clean subcommand tokens
        var isMock = false
        var isMcp = false
        var allowPhysicalKeyboard = ProcessInfo.processInfo.environment["LACONIQ_ALLOW_KEYBOARD"] == "1"
        var explicitInteractionMode: DesktopInteractionMode? = nil
        var allowedApps: [String] = []
        var session = "default"
        var cleanTokens: [String] = []

        var i = 0
        while i < rawArgs.count {
            let token = rawArgs[i]
            if token == "--mock" {
                isMock = true
                i += 1
            } else if token == "--enable-keyboard" || token == "--allow-physical-keyboard" || token == "-k" {
                allowPhysicalKeyboard = true
                i += 1
            } else if token == "--confirm-isolated-session" {
                i += 1
            } else if token == "--interaction-mode" {
                guard i + 1 < rawArgs.count, let parsed = DesktopInteractionMode(rawValue: rawArgs[i + 1].lowercased()) else {
                    printJSONError(code: "INVALID_ARGUMENTS", message: "Unsupported or missing --interaction-mode (expected background, handover, or isolated)", exitCode: .invalidArguments)
                    return CLIExitCode.invalidArguments.rawValue
                }
                explicitInteractionMode = parsed
                if parsed == .handover || parsed == .isolated {
                    allowPhysicalKeyboard = true
                }
                i += 2
            } else if token.hasPrefix("--interaction-mode=") {
                let rawMode = String(token.dropFirst("--interaction-mode=".count)).lowercased()
                guard let parsed = DesktopInteractionMode(rawValue: rawMode) else {
                    printJSONError(code: "INVALID_ARGUMENTS", message: "Unsupported --interaction-mode '\(rawMode)'", exitCode: .invalidArguments)
                    return CLIExitCode.invalidArguments.rawValue
                }
                explicitInteractionMode = parsed
                if parsed == .handover || parsed == .isolated {
                    allowPhysicalKeyboard = true
                }
                i += 1
            } else if token == "--allow-app" {
                if i + 1 < rawArgs.count {
                    allowedApps.append(rawArgs[i + 1])
                    i += 2
                } else {
                    printJSONError(code: "INVALID_ARGUMENTS", message: "Missing value for option '--allow-app'", exitCode: .invalidArguments)
                    return CLIExitCode.invalidArguments.rawValue
                }
            } else if token.hasPrefix("--allow-app=") {
                allowedApps.append(String(token.dropFirst("--allow-app=".count)))
                i += 1
            } else if token == "--mcp" {
                isMcp = true
                i += 1
            } else if token == "--format" || token == "-f" {
                if i + 1 < rawArgs.count {
                    i += 2 // Skip format value (e.g. json)
                } else {
                    i += 1
                }
            } else if token.hasPrefix("--format=") || token.hasPrefix("-f=") {
                i += 1
            } else if token == "--session" || token == "-s" {
                if i + 1 < rawArgs.count {
                    session = rawArgs[i + 1]
                    i += 2
                } else {
                    logError("Missing value for option '--session'")
                    printJSONError(code: "INVALID_ARGUMENTS", message: "Missing value for option '--session'", exitCode: .invalidArguments)
                    return CLIExitCode.invalidArguments.rawValue
                }
            } else if token.hasPrefix("--session=") {
                session = String(token.dropFirst("--session=".count))
                i += 1
            } else if token.hasPrefix("-s=") {
                session = String(token.dropFirst("-s=".count))
                i += 1
            } else {
                cleanTokens.append(token)
                i += 1
            }
        }

        if isMcp || cleanTokens.first == "mcp" {
            let activeMode = explicitInteractionMode ?? (allowPhysicalKeyboard ? .isolated : .background)
            logInfo("Launching MCP stdio server mode (interactionMode=\(activeMode.rawValue)). Handshake: \(CorridorIdentity.handshake)")
            return CLIExitCode.success.rawValue
        }

        guard !cleanTokens.isEmpty else {
            printHelp()
            return CLIExitCode.invalidArguments.rawValue
        }

        // 2. Parse command
        let command: CLICommand
        do {
            command = try parseCommand(cleanTokens, defaultSession: session)
        } catch let err as CLIError {
            logError(err.localizedDescription)
            printJSONError(code: "INVALID_ARGUMENTS", message: err.localizedDescription, exitCode: .invalidArguments)
            return CLIExitCode.invalidArguments.rawValue
        } catch {
            logError("Unexpected error during parsing: \(error.localizedDescription)")
            printJSONError(code: "INVALID_ARGUMENTS", message: error.localizedDescription, exitCode: .invalidArguments)
            return CLIExitCode.invalidArguments.rawValue
        }

        if case .help = command {
            printHelp()
            return CLIExitCode.success.rawValue
        }

        if case .version = command {
            printJSONEnvelope(command: "version", data: [
                "handshake": CorridorIdentity.handshake,
                "version": CorridorIdentity.version,
                "name": CorridorIdentity.displayName,
                "package": CorridorIdentity.packageId,
                "command": CorridorIdentity.command,
                "app_id": CorridorIdentity.appId,
                "page": CorridorIdentity.page
            ])
            return CLIExitCode.success.rawValue
        }

        // 3. Resolve driver & service
        let service: DesktopServiceProtocol
        if let customService = serviceOverride {
            service = customService
        } else {
            let driver: PlatformAccessibilityDriver
            if let customDriver = driverOverride {
                driver = customDriver
            } else if isMock {
                driver = resolveMockDriver()
            } else {
                guard let native = resolveNativeDriver() else {
                    logError("No accessibility driver available on this platform.")
                    printJSONError(code: "INTERNAL_ERROR", message: "No accessibility driver available.", exitCode: .internalError)
                    return CLIExitCode.internalError.rawValue
                }
                driver = native
            }

            if isMock {
                logInfo("Running with MockAccessibilityDriver (--mock engaged).")
            }

            do {
                service = try DesktopService(
                    driver: driver,
                    configuration: DesktopServiceConfiguration(
                        requireApprovalForMutations: true,
                        allowPhysicalKeyboard: allowPhysicalKeyboard,
                        interactionMode: explicitInteractionMode ?? .isolated,
                        allowedApps: allowedApps,
                        defaultSessionId: session
                    )
                )
            } catch {
                logError("Failed to initialize DesktopService: \(error.localizedDescription)")
                printJSONError(code: "INTERNAL_ERROR", message: error.localizedDescription, exitCode: .internalError)
                return CLIExitCode.internalError.rawValue
            }
        }

        // 4. Dispatch command
        return dispatchCommand(command: command, service: service, session: session)
    }

    private func resolveMockDriver() -> PlatformAccessibilityDriver {
        // Return a mock driver instance or generic stub
        return UnverifiedAccessibilityDriver(platformName: "mock")
    }

    private func resolveNativeDriver() -> PlatformAccessibilityDriver? {
        return nil // Injected by main.swift or tests
    }

    // MARK: - Command Dispatch

    private func dispatchCommand(
        command: CLICommand,
        service: DesktopServiceProtocol,
        session: String
    ) -> Int32 {
        do {
            switch command {
            case .status:
                let status = try service.status(promptIfNeeded: false)
                let exitCode: CLIExitCode = status.isGranted ? .success : .permissionsMissing
                logInfo("Accessibility permission: \(status.isGranted ? "granted" : "denied")")
                printJSONEnvelope(command: "status", data: CLIStatusData(
                    accessibility: status.isGranted ? "granted" : "denied",
                    platform: status.platform,
                    osVersion: status.osVersion,
                    architecture: status.architecture,
                    isTrusted: status.isGranted
                ))
                return exitCode.rawValue

            case .doctor:
                let status = try service.status(promptIfNeeded: false)
                let exitCode: CLIExitCode = status.isGranted ? .success : .permissionsMissing
                logInfo("Accessibility trust: \(status.isGranted ? "granted" : "denied")")
                printJSONEnvelope(command: "doctor", data: CLIDoctorData(
                    binaryPath: currentBinaryPath(),
                    accessibility: status.isGranted ? "granted" : "denied",
                    isTrusted: status.isGranted
                ))
                return exitCode.rawValue

            case .permissions(let prompt):
                let status = try service.permissions(promptIfNeeded: prompt)
                let exitCode: CLIExitCode = status.isGranted ? .success : .permissionsMissing
                printJSONEnvelope(command: "permissions", data: CLIPermissionsData(
                    accessibility: status.isGranted ? "granted" : "denied",
                    isGranted: status.isGranted,
                    canPrompt: status.canPrompt,
                    guidance: status.statusDescription
                ))
                return exitCode.rawValue

            case .listApps:
                let apps = try service.listApplications()
                printJSONEnvelope(command: "list-apps", data: ["apps": apps])
                return CLIExitCode.success.rawValue

            case .listWindows:
                let windows = try service.listWindows()
                printJSONEnvelope(command: "list-windows", data: ["windows": windows])
                return CLIExitCode.success.rawValue

            case .snapshot(let appQuery, let maxDepth, let skeleton, let windowId, let customSession):
                let effectiveSession = customSession ?? session
                let opts = SnapshotOptions(
                    skeleton: skeleton,
                    maxDepth: maxDepth ?? 12,
                    targetWindowId: windowId
                )
                let snapshot = try service.snapshot(app: appQuery, options: opts, sessionId: effectiveSession)
                printJSONEnvelope(command: "snapshot", data: snapshot)
                return CLIExitCode.success.rawValue

            case .click(let refId, let headed, let approvalTicket, let customSession):
                let effectiveSession = customSession ?? session
                if let ticketId = approvalTicket {
                    // Turn 2 Resumption with Pre-consumption Validation
                    let result = try service.executeTicket(
                        ticketId: ticketId,
                        expectedAction: "click",
                        expectedRefId: refId,
                        expectedArguments: ["refId": refId, "headed": String(headed)],
                        sessionId: effectiveSession,
                        callerId: nil,
                        spaceId: nil
                    )
                    printJSONEnvelope(command: "click", data: result)
                    return CLIExitCode.success.rawValue
                } else {
                    let res = try service.click(refId: refId, headed: headed, sessionId: effectiveSession)
                    switch res {
                    case .executed(let result):
                        printJSONEnvelope(command: "click", data: result)
                        return CLIExitCode.success.rawValue
                    case .approvalRequired(let ticket):
                        logWarn("Action 'click' requires human approval. Ticket created: \(ticket.ticketId)")
                        printApprovalRequired(ticket: ticket)
                        return CLIExitCode.approvalRequired.rawValue
                    }
                }

            case .type(let refId, let text, let clear, let approvalTicket, let customSession):
                let effectiveSession = customSession ?? session
                if let ticketId = approvalTicket {
                    let result = try service.executeTicket(
                        ticketId: ticketId,
                        expectedAction: "type",
                        expectedRefId: refId,
                        expectedArguments: ["refId": refId, "text": text, "clearExisting": String(clear)],
                        sessionId: effectiveSession,
                        callerId: nil,
                        spaceId: nil
                    )
                    printJSONEnvelope(command: "type", data: result)
                    return CLIExitCode.success.rawValue
                } else {
                    if let ds = service as? DesktopService {
                        let locator = try ds.referenceStore.getLocator(refId: refId, sessionId: effectiveSession)
                        guard let loc = locator else {
                            throw ServiceError.elementNotFound(refId: refId)
                        }
                        if ds.configuration.requireApprovalForMutations {
                            let ticket = try ds.approvalStore.createTicket(
                                action: "type",
                                locator: loc,
                                arguments: ["refId": refId, "text": text, "clearExisting": String(clear)],
                                metadata: ["refId": refId, "text": text, "clearExisting": String(clear)],
                                sessionId: effectiveSession
                            )
                            try? ds.referenceStore.extendLocatorLifetime(
                                refId: ticket.refId,
                                sessionId: effectiveSession,
                                until: ticket.expiresAt
                            )
                            logWarn("Action 'type' requires human approval. Ticket created: \(ticket.ticketId)")
                            printApprovalRequired(ticket: ticket)
                            return CLIExitCode.approvalRequired.rawValue
                        }
                    }
                    let res = try service.type(refId: refId, text: text, options: TypeOptions(clearExisting: clear), sessionId: effectiveSession)
                    switch res {
                    case .executed(let result):
                        printJSONEnvelope(command: "type", data: result)
                        return CLIExitCode.success.rawValue
                    case .approvalRequired(let ticket):
                        logWarn("Action 'type' requires human approval. Ticket created: \(ticket.ticketId)")
                        printApprovalRequired(ticket: ticket)
                        return CLIExitCode.approvalRequired.rawValue
                    }
                }

            case .setValue(let refId, let value, let approvalTicket, let customSession):
                let effectiveSession = customSession ?? session
                if let ticketId = approvalTicket {
                    let result = try service.executeTicket(
                        ticketId: ticketId,
                        expectedAction: "set-value",
                        expectedRefId: refId,
                        expectedArguments: ["refId": refId, "value": value],
                        sessionId: effectiveSession,
                        callerId: nil,
                        spaceId: nil
                    )
                    printJSONEnvelope(command: "set-value", data: result)
                    return CLIExitCode.success.rawValue
                } else {
                    let res = try service.setValue(refId: refId, value: value, sessionId: effectiveSession)
                    switch res {
                    case .executed(let result):
                        printJSONEnvelope(command: "set-value", data: result)
                        return CLIExitCode.success.rawValue
                    case .approvalRequired(let ticket):
                        logWarn("Action 'set-value' requires human approval. Ticket created: \(ticket.ticketId)")
                        printApprovalRequired(ticket: ticket)
                        return CLIExitCode.approvalRequired.rawValue
                    }
                }

            case .press(let comboStr, let appName, let windowId, let approvalTicket):
                let combo = try KeyCombo.parse(comboStr)
                if combo.isDestructive {
                    logError("DESTRUCTIVE_SHORTCUT_BLOCKED")
                    printJSONError(code: "DESTRUCTIVE_SHORTCUT_BLOCKED", message: "Shortcut '\(comboStr)' stays blocked. Next: choose a shortcut that does not quit, close, or force-quit, then retry.", exitCode: .internalError)
                    return CLIExitCode.internalError.rawValue
                }

                if let ticketId = approvalTicket {
                    let result = try service.executeTicket(
                        ticketId: ticketId,
                        expectedAction: "press",
                        expectedRefId: nil,
                        expectedArguments: ["combo": comboStr, "app": appName, "windowId": windowId ?? ""],
                        sessionId: nil,
                        callerId: nil,
                        spaceId: nil
                    )
                    printJSONEnvelope(command: "press", data: result)
                    return CLIExitCode.success.rawValue
                } else {
                    let res = try service.press(combo: comboStr, app: appName, windowId: windowId, sessionId: nil)
                    switch res {
                    case .executed(let result):
                        printJSONEnvelope(command: "press", data: result)
                        return CLIExitCode.success.rawValue
                    case .approvalRequired(let ticket):
                        logWarn("Action 'press' requires human approval. Ticket: \(ticket.ticketId)")
                        printApprovalRequired(ticket: ticket)
                        return CLIExitCode.approvalRequired.rawValue
                    }
                }

            case .focus(let refId, let approvalTicket, let customSession):
                let effectiveSession = customSession ?? session
                if let ticketId = approvalTicket {
                    let result = try service.executeTicket(
                        ticketId: ticketId,
                        expectedAction: "focus",
                        expectedRefId: refId,
                        expectedArguments: ["refId": refId],
                        sessionId: effectiveSession,
                        callerId: nil,
                        spaceId: nil
                    )
                    printJSONEnvelope(command: "focus", data: result)
                    return CLIExitCode.success.rawValue
                } else {
                    let res = try service.focus(refId: refId, sessionId: effectiveSession)
                    switch res {
                    case .executed(let result):
                        printJSONEnvelope(command: "focus", data: result)
                        return CLIExitCode.success.rawValue
                    case .approvalRequired(let ticket):
                        logWarn("Action 'focus' requires human approval. Ticket created: \(ticket.ticketId)")
                        printApprovalRequired(ticket: ticket)
                        return CLIExitCode.approvalRequired.rawValue
                    }
                }

            case .approve(let ticketId, let approvedBy):
                let approved = try service.approveTicket(ticketId: ticketId, approvedBy: approvedBy ?? "cli_operator")
                printJSONEnvelope(command: "approve", data: CLIApproveData(ticketId: ticketId, status: approved.status.rawValue))
                let scopeNote = CorridorIdentity.approvalScopeNote(scope: approved.metadata["approvalScope"], app: approved.metadata["approvalApp"])
                FileHandle.standardError.write(Data((scopeNote + "\n").utf8))
                return CLIExitCode.success.rawValue

            case .reject(let ticketId, let reason, let rejectedBy):
                let rejected = try service.rejectTicket(ticketId: ticketId, rejectedBy: rejectedBy ?? "cli_operator", reason: reason)
                printJSONEnvelope(command: "reject", data: CLIRejectData(ticketId: ticketId, status: rejected.status.rawValue, reason: reason ?? ""))
                return CLIExitCode.success.rawValue

            case .ticket(let ticketId):
                guard let ticket = try service.getTicket(ticketId: ticketId) else {
                    printJSONError(code: "TICKET_NOT_FOUND", message: "Approval ticket '\(ticketId)' not found.", exitCode: .notFound)
                    return CLIExitCode.notFound.rawValue
                }
                let redacted = RedactedTicketResponse(
                    ticketId: ticket.ticketId,
                    action: ticket.action,
                    refId: ticket.refId,
                    role: ticket.locator.role,
                    status: ticket.status.rawValue,
                    targetDigest: ticket.targetDigest,
                    argumentsDigest: ticket.argumentsDigest,
                    createdAt: ticket.createdAt,
                    expiresAt: ticket.expiresAt,
                    instructions: CorridorIdentity.approveInstruction(ticketId: ticket.ticketId)
                )
                printJSONEnvelope(command: "ticket", data: redacted)
                return CLIExitCode.success.rawValue

            case .diff(let appName, let customSession):
                let effectiveSession = customSession ?? session
                let snap = try service.snapshot(app: appName, options: .default, sessionId: effectiveSession)
                if let diff = snap.diff {
                    printJSONEnvelope(command: "diff", data: diff)
                } else {
                    let emptyDiff = SnapshotDiffResult(
                        baseSnapshotId: "",
                        targetSnapshotId: snap.snapshotId,
                        summary: "First snapshot captured for '\(appName)' (\(snap.elementCount) elements). No prior snapshot to diff against."
                    )
                    printJSONEnvelope(command: "diff", data: emptyDiff)
                }
                return CLIExitCode.success.rawValue

            case .find(let appName, let role, let text, let val, let identifier, let limit, let customSession):
                let effectiveSession = customSession ?? session
                let snap = try service.snapshot(app: appName, options: .default, sessionId: effectiveSession)
                let criteria = ElementQueryCriteria(
                    role: role,
                    titleContains: text,
                    descContains: text,
                    valueContains: val,
                    identifier: identifier,
                    maxResults: limit
                )
                let results = service.queryElements(snapshot: snap, criteria: criteria)
                printJSONEnvelope(command: "find", data: results)
                return CLIExitCode.success.rawValue

            case .verify(let refId, let expectedRole, let expectedValue, let expectedDesc, let customSession):
                let effectiveSession = customSession ?? session
                let res = try service.verifyState(
                    refId: refId,
                    expectedRole: expectedRole,
                    expectedValue: expectedValue,
                    expectedDesc: expectedDesc,
                    sessionId: effectiveSession
                )
                printJSONEnvelope(command: "verify", data: res)
                return CLIExitCode.success.rawValue

            case .takeover(let sess, let opId, let reason):
                let res = try service.initiateTakeover(sessionId: sess, operatorId: opId ?? "operator", reason: reason)
                printJSONEnvelope(command: "takeover", data: res)
                return CLIExitCode.success.rawValue

            case .releaseTakeover(let sess, let cp):
                let res = try service.releaseTakeover(sessionId: sess, checkpoint: cp)
                printJSONEnvelope(command: "release-takeover", data: res)
                return CLIExitCode.success.rawValue

            case .sessionStatus(let sess):
                let res = try service.getSessionControlStatus(sessionId: sess)
                printJSONEnvelope(command: "session-status", data: res)
                return CLIExitCode.success.rawValue

            case .auditVerify:
                let emitter = try AuditEmitter()
                let check = try emitter.verifyAuditLogIntegrity()
                if check.isValid {
                    printJSONEnvelope(
                        command: "audit-verify",
                        data: CLIAuditVerifyData(isValid: true, eventCount: check.eventCount, error: nil)
                    )
                    return CLIExitCode.success.rawValue
                } else {
                    let msg = check.error ?? "Audit log integrity verification failed."
                    logError("AUDIT_INTEGRITY_FAILED: \(msg)")
                    printJSONError(code: "AUDIT_INTEGRITY_FAILED", message: msg, exitCode: .internalError)
                    return CLIExitCode.internalError.rawValue
                }

            case .cleanup:
                let summary = try service.cleanupExpiredState()
                printJSONEnvelope(command: "cleanup", data: summary)
                return CLIExitCode.success.rawValue

            case .mcp, .help, .version:
                return CLIExitCode.success.rawValue
            }
        } catch let err as CommanderError {
            logError("CommanderError \(err.code.rawValue)")
            printJSONError(code: err.code.rawValue, message: err.reason, exitCode: .internalError)
            return err.cliExitCode
        } catch let err as RemoteError {
            logError("RemoteError \(err.code.rawValue)")
            printJSONError(code: err.code.rawValue, message: err.reason, exitCode: .internalError)
            return err.cliExitCode
        } catch let err as ServiceError {
            logError("ServiceError \(err.code)")
            printJSONError(code: err.code, message: err.localizedDescription, exitCode: CLIExitCode(rawValue: err.exitCode) ?? .internalError)
            return err.exitCode
        } catch let err as DriverError {
            let mapped = ServiceError.from(driverError: err)
            logError("DriverError \(mapped.code)")
            printJSONError(code: mapped.code, message: mapped.localizedDescription, exitCode: CLIExitCode(rawValue: mapped.exitCode) ?? .internalError)
            return mapped.exitCode
        } catch let err as ApprovalError {
            let mapped = ServiceError.from(approvalError: err)
            logError("ApprovalError \(mapped.code)")
            printJSONError(code: mapped.code, message: mapped.localizedDescription, exitCode: CLIExitCode(rawValue: mapped.exitCode) ?? .internalError)
            return mapped.exitCode
        } catch let err as ReferenceStoreError {
            let mapped = ServiceError.from(refStoreError: err)
            logError("ReferenceStoreError \(mapped.code)")
            printJSONError(code: mapped.code, message: mapped.localizedDescription, exitCode: CLIExitCode(rawValue: mapped.exitCode) ?? .internalError)
            return mapped.exitCode
        } catch {
            logError("Execution error INTERNAL_ERROR")
            printJSONError(code: "INTERNAL_ERROR", message: "\(error.localizedDescription) Next: retry the command.", exitCode: .internalError)
            return CLIExitCode.internalError.rawValue
        }
    }
}
