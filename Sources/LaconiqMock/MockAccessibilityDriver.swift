import Foundation
import LaconiqCore

// MARK: - Mock Accessibility Driver

public final class MockAccessibilityDriver: PlatformAccessibilityDriver, @unchecked Sendable {
    public var allowPhysicalKeyboard: Bool = false
    public var interactionMode: DesktopInteractionMode = .isolated
    public var handoverConsentStore: HandoverConsentStore? = nil
    public var activeSessionId: String = "default"
    public var simulatedHandoverInterruptionReason: String? = nil
    public var simulatedUserInputActiveReason: String? = nil
    private let lock = NSLock()

    private var apps: [MockApp] = []
    private var isSimulatedPermissionGranted: Bool = true
    private var simulatedCanPrompt: Bool = false
    private var activeSnapshotIndex: Int = 1
    private var activeLocators: [String: ElementLocator] = [:]

    public private(set) var recordedActions: [RecordedAction] = []
    public var onBeforePerformClick: (@Sendable () -> Void)?

    public init() {
        populateDefaultApps()
    }


    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        apps.removeAll()
        recordedActions.removeAll()
        activeLocators.removeAll()
        isSimulatedPermissionGranted = true
        simulatedCanPrompt = false
        activeSnapshotIndex = 1
        populateDefaultApps()
    }

    private func populateDefaultApps() {
        apps = MockDefaultWorld.buildApps()
    }

    // MARK: - Simulation Control APIs

    public func simulatePermission(isGranted: Bool) {
        lock.lock()
        defer { lock.unlock() }
        isSimulatedPermissionGranted = isGranted
        simulatedCanPrompt = !isGranted
    }

    public func simulatePermissionChange(state: DriverPermissionStatus.State) {
        lock.lock()
        defer { lock.unlock() }
        isSimulatedPermissionGranted = (state == .granted)
        simulatedCanPrompt = (state != .granted)
    }

    public func simulateUIChange(appPid: Int32, pathIndices: [Int], newTitle: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let app = apps.first(where: { $0.pid == appPid }),
              let window = app.windows.first else { return }

        if let node = findNode(root: window.rootElement, path: pathIndices) {
            node.title = newTitle
        }
    }

    public func simulateTitleChange(appPid: Int32, elementId: String, newTitle: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let app = apps.first(where: { $0.pid == appPid }) else { return }
        for window in app.windows {
            if let node = findNodeById(root: window.rootElement, id: elementId) {
                node.title = newTitle
            }
        }
    }

    public func simulateElementShift(appPid: Int32, windowId: String, elementId: String, newIndex: Int) {
        lock.lock()
        defer { lock.unlock() }
        guard let app = apps.first(where: { $0.pid == appPid }),
              let window = app.windows.first(where: { $0.id == windowId }) else { return }

        func shiftChild(in parent: MockElementNode) -> Bool {
            if let idx = parent.children.firstIndex(where: { $0.id == elementId }) {
                let elem = parent.children.remove(at: idx)
                let targetIdx = min(max(newIndex, 0), parent.children.count)
                parent.children.insert(elem, at: targetIdx)
                return true
            }
            for child in parent.children {
                if shiftChild(in: child) { return true }
            }
            return false
        }
        _ = shiftChild(in: window.rootElement)
    }

    public func simulateModalOpened(appPid: Int32, modalWindow: MockWindow) {
        lock.lock()
        defer { lock.unlock() }
        if let app = apps.first(where: { $0.pid == appPid }) {
            app.windows.insert(modalWindow, at: 0)
        }
    }

    public func simulateElementRemoved(appPid: Int32, elementId: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let app = apps.first(where: { $0.pid == appPid }) else { return }
        for window in app.windows {
            func removeChild(in parent: MockElementNode) -> Bool {
                if let idx = parent.children.firstIndex(where: { $0.id == elementId }) {
                    parent.children.remove(at: idx)
                    return true
                }
                for child in parent.children {
                    if removeChild(in: child) { return true }
                }
                return false
            }
            _ = removeChild(in: window.rootElement)
        }
    }

    public func simulateProcessExit(pid: Int32) {
        lock.lock()
        defer { lock.unlock() }
        apps.removeAll { $0.pid == pid }
    }

    public func simulateAppTerminated(pid: Int32) {
        simulateProcessExit(pid: pid)
    }

    public func simulatePidRecycle(oldPid: Int32, newApp: MockApp) {
        lock.lock()
        defer { lock.unlock() }
        apps.removeAll { $0.pid == oldPid }
        apps.append(newApp)
    }

    public func addApp(_ app: MockApp) {
        lock.lock()
        defer { lock.unlock() }
        apps.append(app)
    }

    public func removeApp(pid: Int32) {
        simulateProcessExit(pid: pid)
    }

    public func findSimulatedElement(locator: ElementLocator) throws -> MockElementNode? {
        lock.lock()
        defer { lock.unlock() }
        guard let app = apps.first(where: { $0.pid == locator.targetPid }) else {
            return nil
        }
        for window in app.windows {
            if let targetWinId = locator.windowId, window.id != targetWinId {
                continue
            }
            if let node = findNode(root: window.rootElement, path: locator.pathIndices) {
                return node
            }
        }
        return nil
    }

    // MARK: - Internal Tree Navigation Helpers

    private func findNode(root: MockElementNode, path: [Int]) -> MockElementNode? {
        var current = root
        for idx in path {
            guard idx >= 0 && idx < current.children.count else {
                return nil
            }
            current = current.children[idx]
        }
        return current
    }

    private func findNodeById(root: MockElementNode, id: String) -> MockElementNode? {
        if root.id == id { return root }
        for child in root.children {
            if let found = findNodeById(root: child, id: id) {
                return found
            }
        }
        return nil
    }

    // MARK: - PlatformAccessibilityDriver Operations

    public func checkPermissions(promptIfNeeded: Bool) -> DriverPermissionStatus {
        lock.lock()
        defer { lock.unlock() }
        let canPrompt = promptIfNeeded && !isSimulatedPermissionGranted
        return DriverPermissionStatus(
            state: isSimulatedPermissionGranted ? .granted : .denied,
            isGranted: isSimulatedPermissionGranted,
            canPrompt: canPrompt,
            platform: "mock",
            osVersion: "1.0",
            architecture: "arm64",
            guidance: isSimulatedPermissionGranted ? "Permission granted." : "UNVERIFIED: Permissions unverified or denied. Next: run without --mock on a Mac, then turn on accessibility control if macOS asks."
        )
    }

    public func listApplications() throws -> [AppInfo] {
        lock.lock()
        defer { lock.unlock() }
        return apps.map { $0.toAppInfo() }
    }

    public func resolveApplication(query: AppQuery) throws -> ResolvedApp {
        lock.lock()
        defer { lock.unlock() }

        var matches: [MockApp] = []
        if let pid = query.pid {
            matches = apps.filter { $0.pid == pid }
        } else if let bundle = query.bundleId {
            matches = apps.filter { $0.bundleId == bundle }
        } else if let name = query.name {
            matches = apps.filter { $0.name.lowercased() == name.lowercased() }
            if matches.isEmpty {
                matches = apps.filter { $0.name.lowercased().contains(name.lowercased()) }
            }
        }

        if matches.count > 1 {
            throw DriverError.ambiguousApplicationName(query: query, candidates: matches.map { $0.toAppInfo() })
        }
        guard let resolved = matches.first else {
            throw DriverError.applicationNotFound(query: query)
        }
        return resolved.toResolvedApp()
    }

    public func listWindows() throws -> [WindowInfo] {
        lock.lock()
        defer { lock.unlock() }
        var result: [WindowInfo] = []
        for app in apps {
            for win in app.windows {
                result.append(win.toWindowInfo(appName: app.name, pid: app.pid))
            }
        }
        return result
    }

    public func captureSnapshot(app: ResolvedApp, options: SnapshotOptions) throws -> (snapshot: SnapshotResult, locators: [ElementLocator]) {
        lock.lock()
        defer { lock.unlock() }

        guard let targetApp = apps.first(where: { $0.pid == app.pid }) else {
            throw DriverError.applicationNotFound(query: AppQuery(pid: app.pid))
        }

        let snapshotId = "s\(activeSnapshotIndex)"
        activeSnapshotIndex += 1

        var elementCounter = 0
        var locators: [ElementLocator] = []

        // Choose windows to snapshot
        let targetWindows: [MockWindow]
        if let windowId = options.targetWindowId {
            targetWindows = targetApp.windows.filter { $0.id == windowId }
        } else {
            targetWindows = targetApp.windows
        }

        guard let primaryWindow = targetWindows.first else {
            throw DriverError.windowNotFound(windowId: options.targetWindowId ?? "default")
        }

        func traverse(
            node: MockElementNode,
            windowId: String,
            path: [Int],
            depth: Int
        ) -> UIElementNode? {
            guard depth <= options.maxDepth else { return nil }
            guard elementCounter < options.maxElementCount else { return nil }

            elementCounter += 1
            let refId = "@\(snapshotId):e\(elementCounter)"

            let locator = ElementLocator(
                refId: refId,
                targetPid: targetApp.pid,
                bundleId: targetApp.bundleId,
                processStartTime: targetApp.processStartTime,
                windowId: windowId,
                pathIndices: path,
                role: node.role,
                subrole: node.subrole,
                identifier: node.id,
                titleHash: node.computeTitleHash(),
                isSecure: node.isSecure || node.subrole == "AXSecureTextField"
            )
            locators.append(locator)
            activeLocators[refId] = locator

            var uiNode = node.toUINode(refId: refId, includeBounds: options.includeBounds)

            var childUINodes: [UIElementNode] = []
            for (idx, child) in node.children.enumerated() {
                if elementCounter >= options.maxElementCount { break }
                if let childUI = traverse(node: child, windowId: windowId, path: path + [idx], depth: depth + 1) {
                    childUINodes.append(childUI)
                }
            }

            uiNode.children = childUINodes

            // Skeleton filtering
            if options.skeleton && depth > 1 && node.actions.isEmpty && childUINodes.isEmpty && (node.title == nil || node.title!.isEmpty) {
                if node.role == "AXGroup" || node.role == "AXGenericElement" {
                    return nil
                }
            }

            return uiNode
        }

        guard let rootUINode = traverse(
            node: primaryWindow.rootElement,
            windowId: primaryWindow.id,
            path: [],
            depth: 0
        ) else {
            throw DriverError.internalError(message: "Failed to build mock UI tree.")
        }

        let snapshotResult = SnapshotResult(
            snapshotId: snapshotId,
            appName: targetApp.name,
            pid: targetApp.pid,
            elementCount: elementCounter,
            tree: rootUINode
        )

        return (snapshot: snapshotResult, locators: locators)
    }

    public func performClick(locator: ElementLocator) throws -> ActionExecutionResult {
        let outcome = try verifyElement(locator: locator)
        guard outcome.isVerified else {
            throw DriverError.targetVerificationFailed(reason: outcome.reason)
        }

        let hook: (@Sendable () -> Void)? = {
            lock.lock()
            defer { lock.unlock() }
            return onBeforePerformClick
        }()
        hook?()

        lock.lock()
        defer { lock.unlock() }

        guard let app = apps.first(where: { $0.pid == locator.targetPid }) else {
            throw DriverError.elementNotFound(refId: locator.refId)
        }
        for win in app.windows {
            if let node = findNode(root: win.rootElement, path: locator.pathIndices) {
                node.onClick?()
                recordedActions.append(RecordedAction(action: "click", refId: locator.refId, payload: nil))
                return ActionExecutionResult(
                    outcome: .confirmed,
                    action: "click",
                    targetRefId: locator.refId,
                    message: "Clicked element \(locator.refId)"
                )
            }
        }
        throw DriverError.elementNotFound(refId: locator.refId)
    }

    public func performSetValue(locator: ElementLocator, value: String) throws -> ActionExecutionResult {
        let outcome = try verifyElement(locator: locator)
        guard outcome.isVerified else {
            throw DriverError.targetVerificationFailed(reason: outcome.reason)
        }

        lock.lock()
        defer { lock.unlock() }

        guard let app = apps.first(where: { $0.pid == locator.targetPid }) else {
            throw DriverError.elementNotFound(refId: locator.refId)
        }
        for win in app.windows {
            if let node = findNode(root: win.rootElement, path: locator.pathIndices) {
                node.value = value
                node.onSetValue?(value)
                recordedActions.append(RecordedAction(action: "set-value", refId: locator.refId, payload: value))
                return ActionExecutionResult(
                    outcome: .confirmed,
                    action: "set-value",
                    targetRefId: locator.refId,
                    message: "Set value of element \(locator.refId)"
                )
            }
        }
        throw DriverError.elementNotFound(refId: locator.refId)
    }

    public func performFocus(locator: ElementLocator) throws -> ActionExecutionResult {
        let outcome = try verifyElement(locator: locator)
        guard outcome.isVerified else {
            throw DriverError.targetVerificationFailed(reason: outcome.reason)
        }

        lock.lock()
        defer { lock.unlock() }

        guard let app = apps.first(where: { $0.pid == locator.targetPid }) else {
            throw DriverError.elementNotFound(refId: locator.refId)
        }
        for win in app.windows {
            if let node = findNode(root: win.rootElement, path: locator.pathIndices) {
                node.isFocused = true
                recordedActions.append(RecordedAction(action: "focus", refId: locator.refId, payload: nil))
                return ActionExecutionResult(
                    outcome: .confirmed,
                    action: "focus",
                    targetRefId: locator.refId,
                    message: "Focused element \(locator.refId)"
                )
            }
        }
        throw DriverError.elementNotFound(refId: locator.refId)
    }

    public func performType(locator: ElementLocator, text: String, options: TypeOptions) throws -> ActionExecutionResult {
        if interactionMode == .background {
            throw DriverError.sharedInputRequiresHandover(
                action: "type",
                reason: "Active interaction mode is 'background'."
            )
        }
        let outcome = try verifyElement(locator: locator)
        guard outcome.isVerified else {
            throw DriverError.targetVerificationFailed(reason: outcome.reason)
        }

        lock.lock()
        defer { lock.unlock() }

        if interactionMode == .handover {
            if let activeReason = simulatedUserInputActiveReason {
                throw DriverError.userInputActive(action: "type", reason: activeReason)
            }
            if let interruptReason = simulatedHandoverInterruptionReason {
                throw DriverError.handoverInterrupted(action: "type", reason: interruptReason)
            }
        }

        guard let app = apps.first(where: { $0.pid == locator.targetPid }) else {
            throw DriverError.elementNotFound(refId: locator.refId)
        }
        for win in app.windows {
            if let node = findNode(root: win.rootElement, path: locator.pathIndices) {
                node.isFocused = true
                if options.clearExisting {
                    node.value = text
                } else {
                    node.value = (node.value ?? "") + text
                }
                recordedActions.append(RecordedAction(action: "type", refId: locator.refId, payload: text))
                return ActionExecutionResult(
                    outcome: .confirmed,
                    action: "type",
                    targetRefId: locator.refId,
                    message: "Typed text into element \(locator.refId)"
                )
            }
        }
        throw DriverError.elementNotFound(refId: locator.refId)
    }

    public func performPress(combo: KeyCombo, targetApp: ResolvedApp, targetWindow: WindowInfo?) throws -> ActionExecutionResult {
        if interactionMode == .background {
            throw DriverError.sharedInputRequiresHandover(
                action: "press",
                reason: "Active interaction mode is 'background'."
            )
        }
        if combo.isDestructive {
            throw DriverError.destructiveShortcutBlocked(combo: combo.rawString)
        }

        lock.lock()
        defer { lock.unlock() }

        if interactionMode == .handover {
            if let activeReason = simulatedUserInputActiveReason {
                throw DriverError.userInputActive(action: "press", reason: activeReason)
            }
            if let interruptReason = simulatedHandoverInterruptionReason {
                throw DriverError.handoverInterrupted(action: "press", reason: interruptReason)
            }
        }

        guard apps.contains(where: { $0.pid == targetApp.pid }) else {
            throw DriverError.applicationNotFound(query: AppQuery(pid: targetApp.pid))
        }

        recordedActions.append(RecordedAction(action: "press", refId: nil, payload: combo.key))
        return ActionExecutionResult(
            outcome: .confirmed,
            action: "press",
            targetRefId: nil,
            message: "Pressed combo: \(combo.rawString)"
        )
    }

    public func verifyElement(locator: ElementLocator) throws -> VerificationOutcome {
        lock.lock()
        defer { lock.unlock() }

        guard let app = apps.first(where: { $0.pid == locator.targetPid }) else {
            return VerificationOutcome(
                status: .processExited,
                refId: locator.refId,
                reason: "Target application PID \(locator.targetPid) is no longer running."
            )
        }

        // PID recycling check
        if app.bundleId != locator.bundleId || app.processStartTime != locator.processStartTime {
            return VerificationOutcome(
                status: .processRecycled,
                refId: locator.refId,
                reason: "Target PID \(locator.targetPid) was recycled by a different process instance."
            )
        }

        for win in app.windows {
            if let targetWinId = locator.windowId, win.id != targetWinId {
                continue
            }

            guard let node = findNode(root: win.rootElement, path: locator.pathIndices) else {
                return VerificationOutcome(
                    status: .targetNotFound,
                    refId: locator.refId,
                    reason: "Element not found at path \(locator.pathIndices)."
                )
            }

            // Role / ID check
            if node.role != locator.role || (locator.identifier != nil && node.id != locator.identifier) {
                return VerificationOutcome(
                    status: .targetChanged,
                    refId: locator.refId,
                    reason: "Element attributes mutated (role: \(node.role) vs \(locator.role))."
                )
            }

            // Title hash check
            let liveTitleHash = node.computeTitleHash()
            if let expectedHash = locator.titleHash, liveTitleHash != expectedHash {
                return VerificationOutcome(
                    status: .targetChanged,
                    refId: locator.refId,
                    reason: "Element title mutated (hash: \(liveTitleHash ?? "") vs expected \(expectedHash))."
                )
            }

            return VerificationOutcome.valid(refId: locator.refId, digest: locator.canonicalTargetString)
        }

        return VerificationOutcome(
            status: .windowClosed,
            refId: locator.refId,
            reason: "Target window \(locator.windowId ?? "unknown") is closed."
        )
    }
}
