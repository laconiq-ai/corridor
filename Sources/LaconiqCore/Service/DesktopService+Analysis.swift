import Foundation

extension DesktopService {
    // MARK: - Private Helper Methods

    internal func resolveLocator(refId: String, sessionId: String?) throws -> ElementLocator {
        let locator: ElementLocator?
        do {
            locator = try referenceStore.getLocator(refId: refId, sessionId: sessionId ?? configuration.defaultSessionId)
        } catch ReferenceStoreError.sessionNotFound, ReferenceStoreError.locatorNotFound {
            throw ServiceError.elementNotFound(refId: refId)
        } catch let err as ReferenceStoreError {
            throw ServiceError.from(refStoreError: err)
        }

        guard let foundLocator = locator else {
            throw ServiceError.elementNotFound(refId: refId)
        }
        try SelfTargetGuard.assertNotSelfTarget(locator: foundLocator)
        return foundLocator
    }

    internal func isAppWithinAllowScope(pid: Int32, name: String?, bundleId: String?) -> Bool {
        guard !configuration.allowedApps.isEmpty else { return true }
        for rawAllowed in configuration.allowedApps {
            let allowed = rawAllowed.lowercased()
            if allowed == "*" { return true }
            if allowed == "\(pid)" || allowed == "pid:\(pid)" { return true }
            if let b = bundleId?.lowercased(), b == allowed { return true }
            if let n = name?.lowercased(), !n.isEmpty, (n == allowed || n.contains(allowed)) { return true }
        }
        return false
    }

    internal func assertAppInAllowScope(pid: Int32, name: String?, bundleId: String?) throws {
        guard !isAppWithinAllowScope(pid: pid, name: name, bundleId: bundleId) else { return }
        let label = name ?? bundleId ?? "PID \(pid)"
        throw ServiceError.appOutOfScope(app: label, allowedApps: configuration.allowedApps)
    }

    internal func assertLocatorInAllowScope(locator: ElementLocator) throws {
        guard !configuration.allowedApps.isEmpty else { return }
        var resolvedName: String? = nil
        var resolvedBundle: String? = locator.bundleId
        if let resolved = try? driver.resolveApplication(query: .pid(locator.targetPid)) {
            resolvedName = resolved.name
            if resolvedBundle == nil { resolvedBundle = resolved.bundleId }
        }
        try assertAppInAllowScope(pid: locator.targetPid, name: resolvedName, bundleId: resolvedBundle)
    }

    internal func assertForegroundFocusActionPermitted(
        action: String,
        locator: ElementLocator,
        sessionId: String
    ) throws {
        switch configuration.interactionMode {
        case .background:
            throw ServiceError.sharedInputRequiresHandover(
                action: action,
                reason: "Active interaction mode is 'background', which never shifts focus or steals the active window."
            )
        case .handover:
            var appName: String? = nil
            if let resolved = try? driver.resolveApplication(query: .pid(locator.targetPid)) {
                appName = resolved.name
            }
            _ = try handoverConsentStore.requireMatchingActiveGrant(
                sessionId: sessionId,
                targetPid: locator.targetPid,
                targetBundleId: locator.bundleId,
                targetAppName: appName,
                targetWindowId: locator.windowId,
                action: action
            )
        case .isolated:
            break
        }
    }

    internal func assertSharedKeyboardActionPermitted(
        action: String,
        targetPid: Int32,
        targetBundleId: String?,
        targetAppName: String?,
        targetWindowId: String?,
        sessionId: String
    ) throws {
        if configuration.interactionMode == .background {
            throw ServiceError.sharedInputRequiresHandover(
                action: action,
                reason: "Active interaction mode is 'background', which guarantees zero focus changes and zero keyboard injection."
            )
        }
        guard configuration.allowPhysicalKeyboard else {
            throw ServiceError.pilotKeyboardDisabled(
                action: action,
                reason: "This launch does not have typing enabled."
            )
        }
        if configuration.interactionMode == .handover {
            var resolvedName = targetAppName
            if resolvedName == nil, let resolved = try? driver.resolveApplication(query: .pid(targetPid)) {
                resolvedName = resolved.name
            }
            _ = try handoverConsentStore.requireMatchingActiveGrant(
                sessionId: sessionId,
                targetPid: targetPid,
                targetBundleId: targetBundleId,
                targetAppName: resolvedName,
                targetWindowId: targetWindowId,
                action: action
            )
        }
    }

    internal func mapAndLatchDriverFailure(_ err: DriverError, sessionId: String) -> ServiceError {
        if case .handoverInterrupted(_, let reason) = err {
            _ = handoverConsentStore.markInterrupted(sessionId: sessionId, reason: reason)
            _ = try? sessionLockManager.initiateTakeover(
                sessionId: sessionId,
                operatorId: "handover_guard",
                reason: "Handover interrupted (outcome unknown): \(reason)"
            )
        }
        return ServiceError.from(driverError: err)
    }

    internal func verifyLiveTargetOrThrow(locator: ElementLocator) throws {
        let outcome: VerificationOutcome
        do {
            outcome = try driver.verifyElement(locator: locator)
        } catch let err as DriverError {
            throw ServiceError.from(driverError: err)
        }

        guard outcome.isVerified else {
            throw ServiceError.targetVerificationFailed(
                reason: outcome.reason,
                status: outcome.status.rawValue
            )
        }
    }

    internal func createApprovalTicket(
        action: String,
        locator: ElementLocator,
        arguments: [String: String],
        metadata: [String: String] = [:],
        sessionId: String? = nil,
        callerId: String? = nil,
        spaceId: String? = nil
    ) throws -> ApprovalTicket {
        var meta = metadata
        for (k, v) in arguments {
            meta[k] = v
        }
        meta["approvalScope"] = approvalScopeForNewTicket(locator: locator)
        meta["approvalApp"] = SessionApprovalPolicy.appKey(for: locator)
        if let reason = SessionApprovalPolicy.alwaysAskReason(for: locator) {
            meta["approvalAlwaysAsk"] = reason
        }
        let activeSession = sessionId ?? configuration.defaultSessionId
        do {
            let ticket = try approvalStore.createTicket(
                action: action,
                locator: locator,
                arguments: arguments,
                metadata: meta,
                sessionId: activeSession,
                callerId: callerId,
                spaceId: spaceId
            )
            // The ticket copy lasts for the approval TTL. Keep the session locator
            // alive for the same window so this process can retry after CLI approve.
            // Press targets are synthetic and are not stored as element refs.
            try? referenceStore.extendLocatorLifetime(
                refId: ticket.refId,
                sessionId: activeSession,
                until: ticket.expiresAt
            )
            return ticket
        } catch let err as ApprovalError {
            throw ServiceError.from(approvalError: err)
        }
    }

    internal func extractArgumentsDictionary(from ticket: ApprovalTicket) -> [String: String] {
        var args: [String: String] = [:]
        switch ticket.action {
        case "click":
            args["refId"] = ticket.refId
            if let headed = ticket.metadata["headed"] { args["headed"] = headed }
        case "set-value":
            args["refId"] = ticket.refId
            if let val = ticket.metadata["value"] { args["value"] = val }
        case "focus":
            args["refId"] = ticket.refId
        case "type":
            args["refId"] = ticket.refId
            if let text = ticket.metadata["text"] { args["text"] = text }
            if let clear = ticket.metadata["clearExisting"] { args["clearExisting"] = clear }
        case "press":
            if let combo = ticket.metadata["combo"] { args["combo"] = combo }
            if let app = ticket.metadata["app"] { args["app"] = app }
            if let win = ticket.metadata["windowId"] { args["windowId"] = win }
        default:
            break
        }
        return args
    }

    internal func parseKeyComboSafe(_ combo: String) throws -> KeyCombo {
        return try KeyCombo.parse(combo)
    }

    // MARK: - Advanced Observe–Act–Verify & Diff Primitives

    public func diffSnapshots(base: SnapshotResult, target: SnapshotResult) -> SnapshotDiffResult {
        var baseMap: [String: UIElementNode] = [:]
        var targetMap: [String: UIElementNode] = [:]

        func flatten(_ node: UIElementNode, prefix: String, into map: inout [String: UIElementNode]) {
            let key: String
            if let id = node.identifier, !id.isEmpty {
                key = "\(node.role):id:\(id)"
            } else {
                let suffix = node.refId.split(separator: ":").last.map(String.init) ?? node.refId
                key = "\(node.role):\(prefix):\(suffix)"
            }
            map[key] = node
            for (idx, child) in node.children.enumerated() {
                flatten(child, prefix: "\(prefix)/\(idx)", into: &map)
            }
        }

        flatten(base.tree, prefix: "0", into: &baseMap)
        flatten(target.tree, prefix: "0", into: &targetMap)

        var added: [UIElementNode] = []
        var removed: [String] = []
        var modified: [ElementMutation] = []

        for (key, targetNode) in targetMap {
            if let baseNode = baseMap[key] {
                var changes: [String: AttributeChange] = [:]
                if baseNode.value != targetNode.value {
                    changes["value"] = AttributeChange(from: baseNode.value, to: targetNode.value)
                }
                if baseNode.title != targetNode.title {
                    changes["title"] = AttributeChange(from: baseNode.title, to: targetNode.title)
                }
                if baseNode.desc != targetNode.desc {
                    changes["description"] = AttributeChange(from: baseNode.desc, to: targetNode.desc)
                }
                if baseNode.isFocused != targetNode.isFocused {
                    changes["is_focused"] = AttributeChange(from: String(baseNode.isFocused), to: String(targetNode.isFocused))
                }
                if baseNode.isEnabled != targetNode.isEnabled {
                    changes["is_enabled"] = AttributeChange(from: String(baseNode.isEnabled), to: String(targetNode.isEnabled))
                }
                if !changes.isEmpty {
                    modified.append(ElementMutation(refId: targetNode.refId, role: targetNode.role, changes: changes))
                }
            } else {
                added.append(targetNode)
            }
        }

        for (key, baseNode) in baseMap {
            if targetMap[key] == nil {
                removed.append(baseNode.refId)
            }
        }

        let summary = "Diff between snapshot '\(base.snapshotId)' and '\(target.snapshotId)': +\(added.count) added, -\(removed.count) removed, ~\(modified.count) modified."
        return SnapshotDiffResult(
            baseSnapshotId: base.snapshotId,
            targetSnapshotId: target.snapshotId,
            addedElements: added,
            removedRefIds: removed,
            modifiedElements: modified,
            summary: summary
        )
    }

    public func queryElements(snapshot: SnapshotResult, criteria: ElementQueryCriteria) -> [ElementQueryResult] {
        var matches: [ElementQueryResult] = []
        let maxCount = criteria.maxResults ?? 25

        func search(_ node: UIElementNode) {
            var score: Double = 0.0
            var reasons: [String] = []

            if let targetRole = criteria.role {
                let roleMatched = node.role.localizedCaseInsensitiveContains(targetRole) ||
                    (node.subrole?.localizedCaseInsensitiveContains(targetRole) == true)
                if !roleMatched {
                    for child in node.children { search(child) }
                    return
                }
                score += 0.2
                reasons.append("role '\(node.role)'")
            }

            if let query = criteria.titleContains {
                guard let title = node.title, !title.isEmpty else {
                    for child in node.children { search(child) }
                    return
                }
                if title.localizedCaseInsensitiveContains(query) {
                    let exact = title.lowercased() == query.lowercased()
                    score += exact ? 0.4 : 0.25
                    reasons.append("title")
                } else {
                    for child in node.children { search(child) }
                    return
                }
            }

            if let query = criteria.descContains {
                guard let desc = node.desc, !desc.isEmpty else {
                    for child in node.children { search(child) }
                    return
                }
                if desc.localizedCaseInsensitiveContains(query) {
                    score += 0.2
                    reasons.append("desc")
                } else {
                    for child in node.children { search(child) }
                    return
                }
            }

            if let query = criteria.valueContains {
                guard let val = node.value, !val.isEmpty else {
                    for child in node.children { search(child) }
                    return
                }
                if val.localizedCaseInsensitiveContains(query) {
                    score += 0.2
                    reasons.append("value")
                } else {
                    for child in node.children { search(child) }
                    return
                }
            }

            if let query = criteria.identifier {
                guard let ident = node.identifier, !ident.isEmpty else {
                    for child in node.children { search(child) }
                    return
                }
                if ident.localizedCaseInsensitiveContains(query) {
                    let exact = ident.lowercased() == query.lowercased()
                    score += exact ? 0.4 : 0.25
                    reasons.append("identifier")
                } else {
                    for child in node.children { search(child) }
                    return
                }
            }

            if let focused = criteria.isFocused {
                if node.isFocused != focused {
                    for child in node.children { search(child) }
                    return
                }
                score += 0.1
                reasons.append("focus")
            }

            if let enabled = criteria.isEnabled {
                if node.isEnabled != enabled {
                    for child in node.children { search(child) }
                    return
                }
                score += 0.05
                reasons.append("enabled")
            }

            let finalScore = min(1.0, max(0.1, score))
            let reasonStr = reasons.isEmpty ? "All matched" : "Matched: \(reasons.joined(separator: ", "))"
            matches.append(ElementQueryResult(
                refId: node.refId,
                role: node.role,
                title: node.title,
                desc: node.desc,
                value: node.value,
                bounds: node.bounds,
                matchScore: finalScore,
                reason: reasonStr
            ))

            for child in node.children {
                search(child)
            }
        }

        search(snapshot.tree)
        matches.sort { $0.matchScore > $1.matchScore }
        if matches.count > maxCount {
            return Array(matches.prefix(maxCount))
        }
        return matches
    }

    public func verifyState(
        refId: String,
        expectedRole: String? = nil,
        expectedValue: String? = nil,
        expectedDesc: String? = nil,
        sessionId: String? = nil
    ) throws -> StateVerificationResult {
        let startTime = Date()
        let activeSession = sessionId ?? configuration.defaultSessionId

        guard let locator = try? resolveLocator(refId: refId, sessionId: activeSession) else {
            let duration = Date().timeIntervalSince(startTime) * 1000.0
            if expectedValue == nil && expectedRole == nil && expectedDesc == nil {
                return StateVerificationResult(
                    outcome: .confirmed,
                    targetRefId: refId,
                    message: "Target element '\(refId)' confirmed absent from session.",
                    verifiedState: ["status": "absent"],
                    durationMs: duration
                )
            } else {
                return StateVerificationResult(
                    outcome: .notCompleted,
                    targetRefId: refId,
                    message: "Target locator '\(refId)' not found in session '\(activeSession)'.",
                    verifiedState: ["status": "locator_not_found"],
                    durationMs: duration
                )
            }
        }

        do {
            let verifyOutcome = try driver.verifyElement(locator: locator)

            if !verifyOutcome.isVerified {
                let duration = Date().timeIntervalSince(startTime) * 1000.0
                if expectedValue == nil && expectedRole == nil && expectedDesc == nil && (verifyOutcome.status == .targetNotFound || verifyOutcome.status == .windowClosed || verifyOutcome.status == .appTerminated) {
                    return StateVerificationResult(
                        outcome: .confirmed,
                        targetRefId: refId,
                        message: "Target element '\(refId)' confirmed dismissed (\(verifyOutcome.status.rawValue)).",
                        verifiedState: ["status": verifyOutcome.status.rawValue],
                        durationMs: duration
                    )
                }
                return StateVerificationResult(
                    outcome: .notCompleted,
                    targetRefId: refId,
                    message: "Target element '\(refId)' live verification failed: \(verifyOutcome.reason)",
                    verifiedState: ["status": verifyOutcome.status.rawValue],
                    durationMs: duration
                )
            }

            var verifiedState: [String: String] = [
                "status": "live",
                "role": locator.role
            ]
            var mismatches: [String] = []

            if let expectedRole = expectedRole {
                if !locator.role.localizedCaseInsensitiveContains(expectedRole) {
                    mismatches.append("role expected '\(expectedRole)', actual '\(locator.role)'")
                }
            }

            if expectedValue != nil || expectedDesc != nil {
                if expectedValue != nil && locator.isSecure {
                    verifiedState["is_secure"] = "true"
                    mismatches.append("value matching refused on protected secure field")
                } else {
                    let resolvedApp = try driver.resolveApplication(query: .pid(locator.targetPid))
                    let liveCapture = try driver.captureSnapshot(
                        app: resolvedApp,
                        options: SnapshotOptions(
                            skeleton: false,
                            maxDepth: SnapshotOptions.maxDepthCap,
                            maxElementCount: SnapshotOptions.maxElementsCap,
                            targetWindowId: locator.windowId
                        )
                    )
                    let liveNode = Self.findLiveNode(in: liveCapture.snapshot.tree, locator: locator)
                    if let expectedValue = expectedValue {
                        if locator.isSecure || liveNode?.value == "[PROTECTED_SECURE_FIELD]" {
                            verifiedState["is_secure"] = "true"
                            mismatches.append("value matching refused on protected secure field")
                        } else {
                            let actualValue = liveNode?.value ?? ""
                            verifiedState["value"] = actualValue
                            if !actualValue.localizedCaseInsensitiveContains(expectedValue) {
                                mismatches.append("value expected '\(expectedValue)', actual '\(actualValue)'")
                            }
                        }
                    }
                    if let expectedDesc = expectedDesc {
                        let actualDesc = liveNode?.desc ?? ""
                        verifiedState["description"] = actualDesc
                        if !actualDesc.localizedCaseInsensitiveContains(expectedDesc) {
                            mismatches.append("description expected '\(expectedDesc)', actual '\(actualDesc)'")
                        }
                    }
                }
            }
            let duration = Date().timeIntervalSince(startTime) * 1000.0

            if mismatches.isEmpty {
                return StateVerificationResult(
                    outcome: .confirmed,
                    targetRefId: refId,
                    message: "Element '\(refId)' state confirmed: live and verified.",
                    verifiedState: verifiedState,
                    durationMs: duration
                )
            } else {
                return StateVerificationResult(
                    outcome: .notCompleted,
                    targetRefId: refId,
                    message: "Element '\(refId)' state mismatch: \(mismatches.joined(separator: ", "))",
                    verifiedState: verifiedState,
                    durationMs: duration
                )
            }
        } catch {
            let duration = Date().timeIntervalSince(startTime) * 1000.0
            return StateVerificationResult(
                outcome: .outcomeUnknown,
                targetRefId: refId,
                message: "Verification could not complete due to driver error: \(error.localizedDescription)",
                verifiedState: ["error": error.localizedDescription],
                durationMs: duration
            )
        }
    }

    // MARK: - Session Exclusivity & Human Takeover Handshake

    internal func assertSessionNotUnderTakeover(sessionId: String) throws {
        let status = try sessionLockManager.getStatus(sessionId: sessionId)
        if status.controlState == .humanTakeover {
            throw ServiceError.humanTakeoverActive(
                sessionId: sessionId,
                reason: status.takeoverReason ?? "Operator in manual control."
            )
        }
    }

    public func initiateTakeover(sessionId: String, operatorId: String, reason: String? = nil) throws -> SessionLockRecord {
        return try sessionLockManager.initiateTakeover(sessionId: sessionId, operatorId: operatorId, reason: reason)
    }

    public func releaseTakeover(sessionId: String, checkpoint: String? = nil) throws -> SessionLockRecord {
        return try sessionLockManager.releaseTakeover(sessionId: sessionId, checkpoint: checkpoint)
    }

    public func getSessionControlStatus(sessionId: String) throws -> SessionLockRecord {
        return try sessionLockManager.getStatus(sessionId: sessionId)
    }

    // MARK: - Controlled Self-Healing Locators

    public func selfHealLocator(locator: ElementLocator, sessionId: String? = nil) throws -> ElementLocator {
        let outcome = try driver.verifyElement(locator: locator)
        if outcome.isVerified {
            return locator
        }

        guard let windowId = locator.windowId else {
            throw ServiceError.targetVerificationFailed(
                reason: "Cannot self-heal element without bound window context: \(outcome.reason)",
                status: outcome.status.rawValue
            )
        }

        let appQuery = AppQuery.pid(locator.targetPid)
        let resolvedApp = try driver.resolveApplication(query: appQuery)
        let snapResult = try driver.captureSnapshot(
            app: resolvedApp,
            options: SnapshotOptions(maxDepth: 35, targetWindowId: windowId)
        )

        var candidates: [ElementLocator] = []
        for loc in snapResult.locators {
            if loc.targetPid == locator.targetPid &&
               loc.bundleId == locator.bundleId &&
               loc.windowId == locator.windowId &&
               loc.role == locator.role {
                if let targetId = locator.identifier, !targetId.isEmpty, loc.identifier == targetId {
                    candidates.append(loc)
                } else if let targetHash = locator.titleHash, loc.titleHash == targetHash {
                    candidates.append(loc)
                }
            }
        }

        guard candidates.count == 1, let healed = candidates.first else {
            throw ServiceError.targetVerificationFailed(
                reason: "Controlled self-healing refused: found \(candidates.count) candidates. Expected exactly 1.",
                status: "self_heal_ambiguous"
            )
        }

        let healedOutcome = try driver.verifyElement(locator: healed)
        guard healedOutcome.isVerified else {
            throw ServiceError.targetVerificationFailed(
                reason: "Self-healed candidate failed verification: \(healedOutcome.reason)",
                status: healedOutcome.status.rawValue
            )
        }

        return healed
    }

    private static func findLiveNode(in root: UIElementNode, locator: ElementLocator) -> UIElementNode? {
        var current: UIElementNode? = root
        for idx in locator.pathIndices {
            guard let node = current, idx >= 0, idx < node.children.count else {
                current = nil
                break
            }
            current = node.children[idx]
        }
        if let matched = current, matched.role == locator.role {
            return matched
        }
        func fallbackSearch(_ node: UIElementNode) -> UIElementNode? {
            if node.role == locator.role,
               let id = locator.identifier, !id.isEmpty,
               node.identifier == id {
                return node
            }
            for child in node.children {
                if let found = fallbackSearch(child) { return found }
            }
            return nil
        }
        return fallbackSearch(root)
    }
}
