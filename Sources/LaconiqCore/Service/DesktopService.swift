import Foundation

/// Pure Swift unified application service coordinating all 10 desktop accessibility
/// operations, reference persistence, 3-mode input safety guardrails (`background`, `handover`, `isolated`),
/// target-application scoping (`--allow-app`), and turn-crossing approvals.
public final class DesktopService: DesktopServiceProtocol, @unchecked Sendable {
    public let driver: PlatformAccessibilityDriver
    public let referenceStore: ReferenceStore
    public let approvalStore: ApprovalStoreProtocol
    public let sessionLockManager: SessionLockManager
    public let handoverConsentStore: HandoverConsentStore
    public let sessionApprovalStore: SessionApprovalStore
    public var configuration: DesktopServiceConfiguration {
        didSet {
            driver.allowPhysicalKeyboard = configuration.allowPhysicalKeyboard
            driver.interactionMode = configuration.interactionMode
        }
    }
    private let lock = NSLock()
    private var lastSnapshotByApp: [String: SnapshotResult] = [:]

    public init(
        driver: PlatformAccessibilityDriver,
        referenceStore: ReferenceStore = ReferenceStore(),
        approvalStore: ApprovalStoreProtocol? = nil,
        sessionLockManager: SessionLockManager? = nil,
        handoverConsentStore: HandoverConsentStore? = nil,
        sessionApprovalStore: SessionApprovalStore? = nil,
        configuration: DesktopServiceConfiguration = .default
    ) throws {
        self.driver = driver
        self.referenceStore = referenceStore
        if let store = approvalStore {
            self.approvalStore = store
        } else {
            self.approvalStore = try ApprovalStore()
        }
        let resolvedLockMgr = sessionLockManager ?? SessionLockManager(baseDirectory: referenceStore.configuration.baseDirectory)
        self.sessionLockManager = resolvedLockMgr
        let resolvedHandover = handoverConsentStore ?? HandoverConsentStore(baseDirectory: resolvedLockMgr.baseDirectory)
        self.handoverConsentStore = resolvedHandover
        self.sessionApprovalStore = sessionApprovalStore ?? SessionApprovalStore(baseDirectory: resolvedLockMgr.baseDirectory)
        self.configuration = configuration
        self.driver.allowPhysicalKeyboard = configuration.allowPhysicalKeyboard
        self.driver.interactionMode = configuration.interactionMode
        self.driver.handoverConsentStore = resolvedHandover
    }

    // MARK: - 1. status
    public func status(promptIfNeeded: Bool = false) throws -> DriverPermissionStatus {
        return driver.checkPermissions(promptIfNeeded: promptIfNeeded)
    }

    // MARK: - 2. permissions
    public func permissions(promptIfNeeded: Bool = true) throws -> DriverPermissionStatus {
        return driver.checkPermissions(promptIfNeeded: promptIfNeeded)
    }

    // MARK: - 3. listApplications
    public func listApplications() throws -> [AppInfo] {
        do {
            let apps = try driver.listApplications()
            guard !configuration.allowedApps.isEmpty else { return apps }
            return apps.filter { isAppWithinAllowScope(pid: $0.pid, name: $0.name, bundleId: $0.bundleId) }
        } catch let err as DriverError {
            throw ServiceError.from(driverError: err)
        }
    }

    // MARK: - 4. listWindows
    public func listWindows() throws -> [WindowInfo] {
        do {
            let windows = try driver.listWindows()
            guard !configuration.allowedApps.isEmpty else { return windows }
            let appsByPid = Dictionary(uniqueKeysWithValues: ((try? driver.listApplications()) ?? []).map { ($0.pid, $0) })
            return windows.filter { win in
                let bundle = appsByPid[win.pid]?.bundleId
                return isAppWithinAllowScope(pid: win.pid, name: win.appName, bundleId: bundle)
            }
        } catch let err as DriverError {
            throw ServiceError.from(driverError: err)
        }
    }

    // MARK: - 5. snapshot
    public func snapshot(
        app: String,
        options: SnapshotOptions = .default,
        sessionId: String? = nil
    ) throws -> SnapshotResult {
        let activeSession = sessionId ?? configuration.defaultSessionId
        do {
            try ReferenceStore.validateSessionId(activeSession)
        } catch let err as ReferenceStoreError {
            throw ServiceError.from(refStoreError: err)
        }

        let query = AppQuery.fromString(app)
        let resolvedApp: ResolvedApp
        do {
            resolvedApp = try driver.resolveApplication(query: query)
        } catch let err as DriverError {
            throw ServiceError.from(driverError: err)
        }
        try SelfTargetGuard.assertNotSelfTarget(app: resolvedApp)
        try assertAppInAllowScope(pid: resolvedApp.pid, name: resolvedApp.name, bundleId: resolvedApp.bundleId)

        let captureResult: (snapshot: SnapshotResult, locators: [ElementLocator])
        do {
            captureResult = try driver.captureSnapshot(app: resolvedApp, options: options)
        } catch let err as DriverError {
            throw ServiceError.from(driverError: err)
        }

        do {
            try referenceStore.save(
                locators: captureResult.locators,
                sessionId: activeSession,
                appPid: resolvedApp.pid,
                bundleId: resolvedApp.bundleId
            )
        } catch let err as ReferenceStoreError {
            throw ServiceError.from(refStoreError: err)
        }

        lock.lock()
        var finalSnapshot = captureResult.snapshot
        let cacheKey = "\(resolvedApp.pid)"
        if let previous = lastSnapshotByApp[cacheKey] {
            let diff = diffSnapshots(base: previous, target: finalSnapshot)
            finalSnapshot.diff = diff
        }
        lastSnapshotByApp[cacheKey] = finalSnapshot
        lastSnapshotByApp[resolvedApp.name] = finalSnapshot
        lock.unlock()

        return finalSnapshot
    }

    // MARK: - 6. click (Background-Safe via AXPress / AXConfirm)
    public func click(
        refId: String,
        headed: Bool = false,
        sessionId: String? = nil
    ) throws -> ServiceActionResult {
        let activeSession = sessionId ?? configuration.defaultSessionId
        try assertSessionNotUnderTakeover(sessionId: activeSession)
        let locator = try resolveLocator(refId: refId, sessionId: activeSession)
        try assertLocatorInAllowScope(locator: locator)

        if configuration.requireApprovalForMutations && !sessionApprovalCovers(locator: locator, sessionId: activeSession) {
            let ticket = try createApprovalTicket(
                action: "click",
                locator: locator,
                arguments: ["refId": refId, "headed": String(headed)],
                sessionId: activeSession
            )
            return .approvalRequired(ticket)
        }

        try verifyLiveTargetOrThrow(locator: locator)
        driver.activeSessionId = activeSession
        do {
            let result = try driver.performClick(locator: locator)
            return .executed(result)
        } catch let err as DriverError {
            throw mapAndLatchDriverFailure(err, sessionId: activeSession)
        }
    }

    // MARK: - 7. setValue (Background-Safe via kAXValueAttribute)
    public func setValue(
        refId: String,
        value: String,
        sessionId: String? = nil
    ) throws -> ServiceActionResult {
        let activeSession = sessionId ?? configuration.defaultSessionId
        try assertSessionNotUnderTakeover(sessionId: activeSession)
        let locator = try resolveLocator(refId: refId, sessionId: activeSession)
        try assertLocatorInAllowScope(locator: locator)

        if configuration.requireApprovalForMutations && !sessionApprovalCovers(locator: locator, sessionId: activeSession) {
            let ticket = try createApprovalTicket(
                action: "set-value",
                locator: locator,
                arguments: ["refId": refId, "value": value],
                metadata: ["value": value],
                sessionId: activeSession
            )
            return .approvalRequired(ticket)
        }

        try verifyLiveTargetOrThrow(locator: locator)
        driver.activeSessionId = activeSession
        do {
            let result = try driver.performSetValue(locator: locator, value: value)
            return .executed(result)
        } catch let err as DriverError {
            throw mapAndLatchDriverFailure(err, sessionId: activeSession)
        }
    }

    // MARK: - 8. focus (Foreground Focus Change - Blocked in Background Mode)
    public func focus(
        refId: String,
        sessionId: String? = nil
    ) throws -> ServiceActionResult {
        let activeSession = sessionId ?? configuration.defaultSessionId
        try assertSessionNotUnderTakeover(sessionId: activeSession)
        let locator = try resolveLocator(refId: refId, sessionId: activeSession)
        try assertLocatorInAllowScope(locator: locator)
        try assertForegroundFocusActionPermitted(action: "focus", locator: locator, sessionId: activeSession)

        if configuration.requireApprovalForMutations && !sessionApprovalCovers(locator: locator, sessionId: activeSession) {
            let ticket = try createApprovalTicket(
                action: "focus",
                locator: locator,
                arguments: ["refId": refId],
                sessionId: activeSession
            )
            return .approvalRequired(ticket)
        }

        try verifyLiveTargetOrThrow(locator: locator)
        driver.activeSessionId = activeSession
        do {
            let result = try driver.performFocus(locator: locator)
            return .executed(result)
        } catch let err as DriverError {
            throw mapAndLatchDriverFailure(err, sessionId: activeSession)
        }
    }

    // MARK: - 9. type (Shared-Keyboard Action - Requires Handover or Isolated Mode)
    public func type(
        refId: String,
        text: String,
        options: TypeOptions = .default,
        sessionId: String? = nil
    ) throws -> ServiceActionResult {
        let activeSession = sessionId ?? configuration.defaultSessionId
        try assertSessionNotUnderTakeover(sessionId: activeSession)
        let locator = try resolveLocator(refId: refId, sessionId: activeSession)
        try assertLocatorInAllowScope(locator: locator)
        try assertSharedKeyboardActionPermitted(
            action: "type",
            targetPid: locator.targetPid,
            targetBundleId: locator.bundleId,
            targetAppName: nil,
            targetWindowId: locator.windowId,
            sessionId: activeSession
        )

        if configuration.requireApprovalForMutations && !sessionApprovalCovers(locator: locator, sessionId: activeSession) {
            let ticket = try createApprovalTicket(
                action: "type",
                locator: locator,
                arguments: ["refId": refId, "text": text, "clearExisting": String(options.clearExisting)],
                metadata: ["text": text, "clearExisting": String(options.clearExisting)],
                sessionId: activeSession
            )
            return .approvalRequired(ticket)
        }

        try verifyLiveTargetOrThrow(locator: locator)
        driver.activeSessionId = activeSession
        do {
            let result = try driver.performType(locator: locator, text: text, options: options)
            return .executed(result)
        } catch let err as DriverError {
            throw mapAndLatchDriverFailure(err, sessionId: activeSession)
        }
    }

    // MARK: - 10. press (Shared-Keyboard Shortcut - Requires Handover or Isolated Mode)
    public func press(
        combo: String,
        app: String?,
        windowId: String?,
        sessionId: String? = nil
    ) throws -> ServiceActionResult {
        let activeSession = sessionId ?? configuration.defaultSessionId
        try assertSessionNotUnderTakeover(sessionId: activeSession)
        let keyCombo: KeyCombo
        do {
            keyCombo = try parseKeyComboSafe(combo)
        } catch let err as DriverError {
            throw ServiceError.from(driverError: err)
        } catch let sErr as ServiceError {
            throw sErr
        } catch {
            throw ServiceError.invalidKeyCombo(combo: combo, reason: error.localizedDescription)
        }

        if keyCombo.isDestructive {
            throw ServiceError.destructiveShortcutBlocked(combo: combo)
        }

        guard let appIdentifier = app, !appIdentifier.isEmpty else {
            throw ServiceError.missingArgument(
                argument: "app",
                usage: "Keyboard combo press must be bound to a target application: --app <name|pid|bundleId>"
            )
        }

        if configuration.interactionMode == .background {
            throw ServiceError.sharedInputRequiresHandover(
                action: "press",
                reason: "Active interaction mode is 'background', which guarantees zero focus changes and zero keyboard injection."
            )
        }

        guard configuration.allowPhysicalKeyboard else {
            throw ServiceError.pilotKeyboardDisabled(
                action: "press",
                reason: "This launch does not have typing enabled."
            )
        }

        let resolvedApp: ResolvedApp
        do {
            resolvedApp = try driver.resolveApplication(query: .fromString(appIdentifier))
        } catch let err as DriverError {
            throw ServiceError.from(driverError: err)
        }
        try SelfTargetGuard.assertNotSelfTarget(app: resolvedApp)
        try assertAppInAllowScope(pid: resolvedApp.pid, name: resolvedApp.name, bundleId: resolvedApp.bundleId)

        var targetWin: WindowInfo? = nil
        if let winId = windowId, !winId.isEmpty {
            let windows = try listWindows()
            targetWin = windows.first(where: { $0.id == winId && $0.pid == resolvedApp.pid })
            if targetWin == nil {
                throw ServiceError.windowNotFound(windowId: winId)
            }
        }

        if configuration.interactionMode == .handover {
            _ = try handoverConsentStore.requireMatchingActiveGrant(
                sessionId: activeSession,
                targetPid: resolvedApp.pid,
                targetBundleId: resolvedApp.bundleId,
                targetAppName: resolvedApp.name,
                targetWindowId: targetWin?.id ?? windowId,
                action: "press"
            )
        }

        let syntheticLocator = ElementLocator(
            refId: "@press:\(resolvedApp.pid)",
            targetPid: resolvedApp.pid,
            bundleId: resolvedApp.bundleId,
            processStartTime: resolvedApp.processStartTime,
            windowId: targetWin?.id ?? windowId,
            pathIndices: [],
            role: "AXApplication",
            identifier: keyCombo.rawString,
            titleHash: DigestEngine.sha256(resolvedApp.name)
        )
        if configuration.requireApprovalForMutations && !sessionApprovalCovers(locator: syntheticLocator, sessionId: activeSession) {
            let ticket = try createApprovalTicket(
                action: "press",
                locator: syntheticLocator,
                arguments: ["combo": combo, "app": appIdentifier, "windowId": windowId ?? ""],
                metadata: ["combo": combo, "app": appIdentifier, "windowId": windowId ?? ""],
                sessionId: activeSession
            )
            return .approvalRequired(ticket)
        }

        driver.activeSessionId = activeSession
        do {
            let result = try driver.performPress(combo: keyCombo, targetApp: resolvedApp, targetWindow: targetWin)
            return .executed(result)
        } catch let err as DriverError {
            throw mapAndLatchDriverFailure(err, sessionId: activeSession)
        }
    }

    // MARK: - Turn-Crossing Approval Operations

    public func approveTicket(ticketId: String, approvedBy: String? = nil) throws -> ApprovalTicket {
        do {
            return try approvalStore.approveTicket(ticketId: ticketId, approvedBy: approvedBy)
        } catch let err as ApprovalError {
            throw ServiceError.from(approvalError: err)
        }
    }

    public func rejectTicket(ticketId: String, rejectedBy: String? = nil, reason: String? = nil) throws -> ApprovalTicket {
        do {
            return try approvalStore.rejectTicket(ticketId: ticketId, rejectedBy: rejectedBy, reason: reason)
        } catch let err as ApprovalError {
            throw ServiceError.from(approvalError: err)
        }
    }

    public func getTicket(ticketId: String) throws -> ApprovalTicket? {
        do {
            return try approvalStore.getTicket(ticketId: ticketId)
        } catch let err as ApprovalError {
            throw ServiceError.from(approvalError: err)
        }
    }

    public func listTickets(status: TicketStatus? = nil) throws -> [ApprovalTicket] {
        do {
            return try approvalStore.listTickets(status: status)
        } catch let err as ApprovalError {
            throw ServiceError.from(approvalError: err)
        }
    }

    // MARK: - Turn 2: Resumed Execution & Dual Digest Verification

    public func executeTicket(
        ticketId: String,
        expectedAction: String? = nil,
        expectedRefId: String? = nil,
        expectedArguments: [String: String]? = nil,
        sessionId: String? = nil,
        callerId: String? = nil,
        spaceId: String? = nil
    ) throws -> ActionExecutionResult {
        guard let existingTicket = try getTicket(ticketId: ticketId) else {
            throw ServiceError.ticketNotFound(ticketId: ticketId)
        }
        try assertSessionNotUnderTakeover(sessionId: existingTicket.sessionId)
        try assertLocatorInAllowScope(locator: existingTicket.locator)

        // Pre-validate interaction mode & handover consent BEFORE consuming ticket so policy refusals don't burn tickets!
        switch existingTicket.action {
        case "focus":
            try assertForegroundFocusActionPermitted(
                action: "focus",
                locator: existingTicket.locator,
                sessionId: existingTicket.sessionId
            )
        case "type":
            try assertSharedKeyboardActionPermitted(
                action: "type",
                targetPid: existingTicket.locator.targetPid,
                targetBundleId: existingTicket.locator.bundleId,
                targetAppName: nil,
                targetWindowId: existingTicket.locator.windowId,
                sessionId: existingTicket.sessionId
            )
        case "press":
            try assertSharedKeyboardActionPermitted(
                action: "press",
                targetPid: existingTicket.locator.targetPid,
                targetBundleId: existingTicket.locator.bundleId,
                targetAppName: existingTicket.metadata["app"],
                targetWindowId: existingTicket.locator.windowId,
                sessionId: existingTicket.sessionId
            )
        default:
            break
        }

        if let expectedAction = expectedAction, existingTicket.action != expectedAction {
            throw ServiceError.actionMismatch(ticketId: ticketId, expected: expectedAction, actual: existingTicket.action)
        }
        if let expectedRefId = expectedRefId, existingTicket.refId != expectedRefId {
            throw ServiceError.targetMismatch(ticketId: ticketId, expectedRefId: expectedRefId, actualRefId: existingTicket.refId)
        }
        if let sessionId = sessionId, existingTicket.sessionId != sessionId {
            throw ServiceError.sessionScopeMismatch(ticketId: ticketId, expectedSession: existingTicket.sessionId, actualSession: sessionId)
        }
        if let callerId = callerId, let ticketCaller = existingTicket.callerId, ticketCaller != callerId {
            throw ServiceError.callerScopeMismatch(ticketId: ticketId, expectedCaller: ticketCaller, actualCaller: callerId)
        }
        if let spaceId = spaceId, let ticketSpace = existingTicket.spaceId, ticketSpace != spaceId {
            throw ServiceError.spaceScopeMismatch(ticketId: ticketId, expectedSpace: ticketSpace, actualSpace: spaceId)
        }
        if let expectedArgs = expectedArguments {
            let computedExpectedArgsDigest = ApprovalTicket.computeArgumentsDigest(expectedArgs)
            if !existingTicket.argumentsDigest.isEmpty && existingTicket.argumentsDigest != computedExpectedArgsDigest {
                throw ServiceError.tamperedArgumentsDigest(ticketId: ticketId, expected: existingTicket.argumentsDigest, actual: computedExpectedArgsDigest)
            }
        }

        let consumedTicket: ApprovalTicket
        do {
            consumedTicket = try approvalStore.consumeTicket(ticketId: ticketId)
        } catch let err as ApprovalError {
            throw ServiceError.from(approvalError: err)
        }

        let computedTargetDigest = ApprovalTicket.computeTargetDigest(locator: consumedTicket.locator)
        if !consumedTicket.targetDigest.isEmpty && computedTargetDigest != consumedTicket.targetDigest {
            _ = try? approvalStore.invalidateTicket(ticketId: ticketId, reason: "Tampered target digest detected.")
            throw ServiceError.tamperedTargetDigest(
                ticketId: ticketId,
                expected: consumedTicket.targetDigest,
                actual: computedTargetDigest
            )
        }

        let argsDictionary = extractArgumentsDictionary(from: consumedTicket)
        let computedArgsDigest = ApprovalTicket.computeArgumentsDigest(argsDictionary)
        if !consumedTicket.argumentsDigest.isEmpty && computedArgsDigest != consumedTicket.argumentsDigest {
            _ = try? approvalStore.invalidateTicket(ticketId: ticketId, reason: "Tampered arguments digest detected.")
            throw ServiceError.tamperedArgumentsDigest(
                ticketId: ticketId,
                expected: consumedTicket.argumentsDigest,
                actual: computedArgsDigest
            )
        }

        if consumedTicket.action != "press" {
            let verificationOutcome: VerificationOutcome
            do {
                verificationOutcome = try driver.verifyElement(locator: consumedTicket.locator)
            } catch let err as DriverError {
                _ = try? approvalStore.invalidateTicket(ticketId: ticketId, reason: err.localizedDescription)
                throw ServiceError.from(driverError: err)
            }

            guard verificationOutcome.isVerified else {
                _ = try? approvalStore.invalidateTicket(ticketId: ticketId, reason: verificationOutcome.reason)
                throw ServiceError.targetVerificationFailed(
                    reason: verificationOutcome.reason,
                    status: verificationOutcome.status.rawValue
                )
            }
        }

        driver.activeSessionId = consumedTicket.sessionId
        let executed: ActionExecutionResult
        do {
            switch consumedTicket.action {
            case "click":
                executed = try driver.performClick(locator: consumedTicket.locator)
            case "set-value":
                let val = consumedTicket.metadata["value"] ?? ""
                executed = try driver.performSetValue(locator: consumedTicket.locator, value: val)
            case "focus":
                executed = try driver.performFocus(locator: consumedTicket.locator)
            case "type":
                let text = consumedTicket.metadata["text"] ?? ""
                let clearExisting = (consumedTicket.metadata["clearExisting"] == "true")
                executed = try driver.performType(
                    locator: consumedTicket.locator,
                    text: text,
                    options: TypeOptions(clearExisting: clearExisting)
                )
            case "press":
                let comboStr = consumedTicket.metadata["combo"] ?? ""
                let keyCombo = try parseKeyComboSafe(comboStr)
                guard !keyCombo.isDestructive else {
                    throw ServiceError.destructiveShortcutBlocked(combo: comboStr)
                }
                let app = ResolvedApp(
                    pid: consumedTicket.locator.targetPid,
                    name: consumedTicket.metadata["app"] ?? "",
                    bundleId: consumedTicket.locator.bundleId,
                    processStartTime: consumedTicket.locator.processStartTime
                )
                var targetWin: WindowInfo? = nil
                if let wid = consumedTicket.locator.windowId, !wid.isEmpty {
                    let wins = try? driver.listWindows()
                    targetWin = wins?.first(where: { $0.id == wid })
                }
                executed = try driver.performPress(combo: keyCombo, targetApp: app, targetWindow: targetWin)
            default:
                throw ServiceError.unsupportedOperation(
                    operation: consumedTicket.action,
                    reason: "Action '\(consumedTicket.action)' cannot be resumed from an approval ticket."
                )
            }
        } catch let err as DriverError {
            throw mapAndLatchDriverFailure(err, sessionId: consumedTicket.sessionId)
        }
        recordSessionApprovalIfGranted(ticket: consumedTicket)
        return executed
    }

    // MARK: - Session approvals

    /// True when an earlier approval in this session covers an action on this target.
    internal func sessionApprovalCovers(locator: ElementLocator, sessionId: String) -> Bool {
        guard configuration.approvalScope == .session,
              SessionApprovalPolicy.alwaysAskReason(for: locator) == nil else { return false }
        return sessionApprovalStore.useGrant(
            sessionId: sessionId,
            appKey: SessionApprovalPolicy.appKey(for: locator),
            holder: currentSessionLockHolder(sessionId: sessionId)
        ) != nil
    }

    /// The agent holding this desktop session's lock right now, or nil when none does.
    internal func currentSessionLockHolder(sessionId: String) -> String? {
        guard let record = try? sessionLockManager.getStatus(sessionId: sessionId),
              let holder = record.lockedBy,
              !record.isExpired else { return nil }
        return holder
    }

    /// The scope a new ticket offers: "session" when approving it may cover later actions.
    internal func approvalScopeForNewTicket(locator: ElementLocator) -> String {
        guard configuration.approvalScope == .session,
              SessionApprovalPolicy.alwaysAskReason(for: locator) == nil else { return "action" }
        return "session"
    }

    private func recordSessionApprovalIfGranted(ticket: ApprovalTicket) {
        guard configuration.approvalScope == .session,
              ticket.metadata["approvalScope"] == "session",
              SessionApprovalPolicy.alwaysAskReason(for: ticket.locator) == nil else { return }
        _ = try? sessionApprovalStore.grant(
            sessionId: ticket.sessionId,
            appKey: SessionApprovalPolicy.appKey(for: ticket.locator),
            ticketId: ticket.ticketId,
            approvedBy: ticket.approvedBy,
            holder: currentSessionLockHolder(sessionId: ticket.sessionId)
        )
    }

    // MARK: - Expired State Cleanup

    public func cleanupExpiredState() throws -> CleanupSummary {
        let purgedTickets: Int
        do {
            purgedTickets = try approvalStore.purgeExpiredTickets()
        } catch let err as ApprovalError {
            throw ServiceError.from(approvalError: err)
        }
        let sweptSessions: Int
        do {
            sweptSessions = try referenceStore.sweepExpiredSessions()
        } catch let err as ReferenceStoreError {
            throw ServiceError.from(refStoreError: err)
        }
        return CleanupSummary(purgedTickets: purgedTickets, sweptSessions: sweptSessions)
    }
}
