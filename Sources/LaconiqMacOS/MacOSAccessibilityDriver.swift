#if os(macOS)
import Foundation
import ApplicationServices
import AppKit
import CoreGraphics
import LaconiqCore

/// Concrete macOS adapter implementing PlatformAccessibilityDriver via AXUIElement, AppKit, and CoreGraphics.
public final class MacOSAccessibilityDriver: PlatformAccessibilityDriver, @unchecked Sendable {
    public static let shared = MacOSAccessibilityDriver()

    private let lock = NSLock()
    private var snapshotCounter: Int = 1
    private var activeLocators: [String: ElementLocator] = [:]

    public let appResolver: AppResolver
    public let elementReader: AXElementReader
    public let actionExecutor: AXActionExecutor

    public var allowPhysicalKeyboard: Bool {
        get { actionExecutor.allowPhysicalKeyboard }
        set { actionExecutor.allowPhysicalKeyboard = newValue }
    }

    public var interactionMode: DesktopInteractionMode {
        get { actionExecutor.interactionMode }
        set { actionExecutor.interactionMode = newValue }
    }

    public var handoverConsentStore: HandoverConsentStore? {
        get { actionExecutor.handoverConsentStore }
        set { actionExecutor.handoverConsentStore = newValue }
    }

    public var activeSessionId: String {
        get { actionExecutor.activeSessionId }
        set { actionExecutor.activeSessionId = newValue }
    }

    public init(
        appResolver: AppResolver = .shared,
        elementReader: AXElementReader = .shared,
        actionExecutor: AXActionExecutor = .shared
    ) {
        self.appResolver = appResolver
        self.elementReader = elementReader
        self.actionExecutor = actionExecutor
    }

    // MARK: - Permissions

    public func checkPermissions(promptIfNeeded: Bool) -> DriverPermissionStatus {
        let isGranted: Bool
        if promptIfNeeded && !AXIsProcessTrusted() {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            isGranted = AXIsProcessTrustedWithOptions(options)
        } else {
            isGranted = AXIsProcessTrusted()
        }

        #if arch(arm64)
        let detectedArch = "arm64"
        #elseif arch(x86_64)
        let detectedArch = "x86_64"
        #else
        let detectedArch = "unknown"
        #endif

        return DriverPermissionStatus(
            state: isGranted ? .granted : .denied,
            isGranted: isGranted,
            canPrompt: !isGranted,
            platform: "macos",
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            architecture: detectedArch,
            guidance: isGranted ? "Accessibility control is trusted." : "Accessibility control is not trusted. Next: turn on the app that starts \(CorridorIdentity.displayName) in System Settings → Privacy & Security → Accessibility, then retry."
        )
    }

    // MARK: - Process & Window Discovery

    public func listApplications() throws -> [AppInfo] {
        return appResolver.listApplications()
    }

    public func resolveApplication(query: AppQuery) throws -> ResolvedApp {
        return try appResolver.resolveApplication(query: query)
    }

    public func listWindows() throws -> [WindowInfo] {
        return appResolver.listWindows()
    }

    // MARK: - Trust Guard

    private func assertAccessibilityTrusted(operation: String) throws {
        guard AXIsProcessTrusted() else {
            throw DriverError.permissionDenied(
                reason: "macOS Accessibility trust is not granted for '\(operation)'."
            )
        }
    }

    // MARK: - Snapshot Capture

    public func captureSnapshot(app: ResolvedApp, options: SnapshotOptions) throws -> (snapshot: SnapshotResult, locators: [ElementLocator]) {
        try SelfTargetGuard.assertNotSelfTarget(app: app)
        try assertAccessibilityTrusted(operation: "snapshot")
        lock.lock()
        let snapId = "s\(ProcessInfo.processInfo.processIdentifier)_\(Int(Date().timeIntervalSince1970) & 0xFFFF)_\(snapshotCounter)"
        snapshotCounter += 1
        lock.unlock()

        let (snapshot, locators, elementMap) = try elementReader.captureSnapshot(
            app: app,
            options: options,
            snapshotId: snapId
        )

        lock.lock()
        for loc in locators {
            activeLocators[loc.refId] = loc
        }
        lock.unlock()

        RefRegistry.shared.registerSnapshot(id: snapId, elements: elementMap)
        return (snapshot: snapshot, locators: locators)
    }

    // MARK: - Native Actions

    public func performClick(locator: ElementLocator) throws -> ActionExecutionResult {
        try SelfTargetGuard.assertNotSelfTarget(locator: locator)
        try assertAccessibilityTrusted(operation: "click")
        let outcome = try verifyElement(locator: locator)
        guard outcome.isVerified else {
            throw DriverError.targetVerificationFailed(reason: outcome.reason)
        }
        guard let element = RefRegistry.shared.resolve(refId: locator.refId) else {
            throw DriverError.elementNotFound(refId: locator.refId)
        }
        return try actionExecutor.performClick(element: element, locator: locator)
    }

    public func performSetValue(locator: ElementLocator, value: String) throws -> ActionExecutionResult {
        try SelfTargetGuard.assertNotSelfTarget(locator: locator)
        try assertAccessibilityTrusted(operation: "set-value")
        let outcome = try verifyElement(locator: locator)
        guard outcome.isVerified else {
            throw DriverError.targetVerificationFailed(reason: outcome.reason)
        }
        guard let element = RefRegistry.shared.resolve(refId: locator.refId) else {
            throw DriverError.elementNotFound(refId: locator.refId)
        }
        return try actionExecutor.performSetValue(element: element, locator: locator, value: value)
    }

    public func performFocus(locator: ElementLocator) throws -> ActionExecutionResult {
        try SelfTargetGuard.assertNotSelfTarget(locator: locator)
        try assertAccessibilityTrusted(operation: "focus")
        let outcome = try verifyElement(locator: locator)
        guard outcome.isVerified else {
            throw DriverError.targetVerificationFailed(reason: outcome.reason)
        }
        guard let element = RefRegistry.shared.resolve(refId: locator.refId) else {
            throw DriverError.elementNotFound(refId: locator.refId)
        }
        return try actionExecutor.performFocus(element: element, locator: locator)
    }

    public func performType(locator: ElementLocator, text: String, options: TypeOptions) throws -> ActionExecutionResult {
        try SelfTargetGuard.assertNotSelfTarget(locator: locator)
        guard actionExecutor.allowPhysicalKeyboard else {
            throw DriverError.pilotKeyboardDisabled(
                action: "type",
                reason: "This launch does not have typing enabled."
            )
        }
        try assertAccessibilityTrusted(operation: "type")
        let outcome = try verifyElement(locator: locator)
        guard outcome.isVerified else {
            throw DriverError.targetVerificationFailed(reason: outcome.reason)
        }
        guard let element = RefRegistry.shared.resolve(refId: locator.refId) else {
            throw DriverError.elementNotFound(refId: locator.refId)
        }
        return try actionExecutor.performType(element: element, locator: locator, text: text, options: options)
    }

    public func performPress(combo: KeyCombo, targetApp: ResolvedApp, targetWindow: WindowInfo?) throws -> ActionExecutionResult {
        try SelfTargetGuard.assertNotSelfTarget(app: targetApp)
        guard actionExecutor.allowPhysicalKeyboard else {
            throw DriverError.pilotKeyboardDisabled(
                action: "press",
                reason: "This launch does not have typing enabled."
            )
        }
        try assertAccessibilityTrusted(operation: "press")
        return try actionExecutor.performPress(combo: combo, targetApp: targetApp, targetWindow: targetWindow)
    }

    // MARK: - 8-Step Live Target Verification

    public func verifyElement(locator: ElementLocator) throws -> VerificationOutcome {
        // Step 1: Check TTL Expiration
        if locator.isExpired {
            return VerificationOutcome(
                status: .targetNotFound,
                refId: locator.refId,
                reason: "Locator has expired. Capture a fresh snapshot."
            )
        }

        // Step 2: PID Liveness Check
        guard appResolver.isProcessAlive(pid: locator.targetPid) else {
            return VerificationOutcome(
                status: .processExited,
                refId: locator.refId,
                reason: "Target application PID \(locator.targetPid) is no longer running."
            )
        }

        // Step 3: PID Recycling Check (Start Time & Bundle ID)
        let liveStartTime = appResolver.getProcessStartTime(pid: locator.targetPid)
        if locator.processStartTime > 0 && abs(liveStartTime - locator.processStartTime) > 0.001 {
            return VerificationOutcome(
                status: .processRecycled,
                refId: locator.refId,
                reason: "Target PID \(locator.targetPid) was recycled by a different process instance (start time mismatch: expected \(locator.processStartTime), live \(liveStartTime))."
            )
        }

        if let expectedBundleId = locator.bundleId {
            let liveBundleId = NSRunningApplication(processIdentifier: locator.targetPid)?.bundleIdentifier
            if liveBundleId != expectedBundleId {
                return VerificationOutcome(
                    status: .processRecycled,
                    refId: locator.refId,
                    reason: "Target PID \(locator.targetPid) bundle ID mismatch: expected '\(expectedBundleId)', got '\(liveBundleId ?? "none")'."
                )
            }
        }

        // Step 4: Window Liveness & Modal Occlusion Check
        let appElement = AXUIElementCreateApplication(locator.targetPid)
        _ = AXUIElementSetMessagingTimeout(appElement, 2.0)

        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement], !windows.isEmpty else {
            return VerificationOutcome(
                status: .windowClosed,
                refId: locator.refId,
                reason: "Target application PID \(locator.targetPid) has no accessible open windows."
            )
        }

        // Modal Occlusion Check: If frontmost window is modal and target is not on the modal
        if let frontWin = windows.first {
            var modalVal: CFTypeRef?
            _ = AXUIElementCopyAttributeValue(frontWin, kAXModalAttribute as CFString, &modalVal)
            let isModal = (modalVal as? Bool) ?? false

            if isModal && windows.count > 1 {
                let modalIdStr = elementReader.getWindowIdentifier(frontWin)
                if locator.windowId != modalIdStr {
                    var titleVal: CFTypeRef?
                    _ = AXUIElementCopyAttributeValue(frontWin, kAXTitleAttribute as CFString, &titleVal)
                    let modalTitle = (titleVal as? String) ?? "Modal Dialog"
                    return VerificationOutcome(
                        status: .targetMutated,
                        refId: locator.refId,
                        reason: "Target window is occluded by modal dialog '\(modalTitle)'. Mutation refused."
                    )
                }
            }
        }

        // Step 5: Root Element Resolution based on locator.rootKind
        let rootElement: AXUIElement
        switch locator.rootKind {
        case .window:
            if let winId = locator.windowId {
                var matchedWindow: AXUIElement?
                for win in windows {
                    if elementReader.getWindowIdentifier(win) == winId {
                        matchedWindow = win
                        break
                    }
                }
                guard let targetWindow = matchedWindow else {
                    return VerificationOutcome(
                        status: .windowClosed,
                        refId: locator.refId,
                        reason: "Target window '\(winId)' is closed or inaccessible."
                    )
                }
                rootElement = targetWindow
            } else {
                guard let firstWin = windows.first else {
                    return VerificationOutcome(
                        status: .windowClosed,
                        refId: locator.refId,
                        reason: "Application has no accessible windows."
                    )
                }
                rootElement = firstWin
            }
        case .application:
            rootElement = appElement
        }

        // Step 6: Re-traverse Live AX Hierarchy via pathIndices
        var currentElement = rootElement
        for (depth, idx) in locator.pathIndices.enumerated() {
            var childVal: CFTypeRef?
            guard AXUIElementCopyAttributeValue(currentElement, kAXChildrenAttribute as CFString, &childVal) == .success,
                  let children = childVal as? [AXUIElement],
                  idx >= 0 && idx < children.count else {
                return VerificationOutcome(
                    status: .targetNotFound,
                    refId: locator.refId,
                    reason: "Element path index \(idx) at depth \(depth) does not exist in live hierarchy (UI shifted)."
                )
            }
            currentElement = children[idx]
        }

        // Step 7: Attribute Verification (Role, Subrole, Identifier, djb2 titleHash)
        var liveRoleVal: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(currentElement, kAXRoleAttribute as CFString, &liveRoleVal)
        let liveRole = (liveRoleVal as? String) ?? "AXUnknown"
        if liveRole != locator.role {
            return VerificationOutcome(
                status: .targetChanged,
                refId: locator.refId,
                reason: "Element role mutated: expected '\(locator.role)', got '\(liveRole)'."
            )
        }

        if let expectedSubrole = locator.subrole {
            var liveSubroleVal: CFTypeRef?
            _ = AXUIElementCopyAttributeValue(currentElement, kAXSubroleAttribute as CFString, &liveSubroleVal)
            let liveSubrole = liveSubroleVal as? String
            if liveSubrole != expectedSubrole {
                return VerificationOutcome(
                    status: .targetChanged,
                    refId: locator.refId,
                    reason: "Element subrole mutated: expected '\(expectedSubrole)', got '\(liveSubrole ?? "nil")'."
                )
            }
        }

        if let expectedId = locator.identifier {
            var liveIdVal: CFTypeRef?
            _ = AXUIElementCopyAttributeValue(currentElement, kAXIdentifierAttribute as CFString, &liveIdVal)
            let liveId = liveIdVal as? String
            if liveId != expectedId {
                return VerificationOutcome(
                    status: .targetChanged,
                    refId: locator.refId,
                    reason: "Element identifier mutated: expected '\(expectedId)', got '\(liveId ?? "nil")'."
                )
            }
        }

        if let expectedTitleHash = locator.titleHash {
            var liveTitleVal: CFTypeRef?
            _ = AXUIElementCopyAttributeValue(currentElement, kAXTitleAttribute as CFString, &liveTitleVal)
            let liveTitle = liveTitleVal as? String
            let liveTitleHash = elementReader.computeTitleHash(liveTitle)
            if liveTitleHash != expectedTitleHash {
                return VerificationOutcome(
                    status: .targetChanged,
                    refId: locator.refId,
                    reason: "Element title mutated: hash '\(liveTitleHash ?? "")' does not match expected '\(expectedTitleHash)'."
                )
            }
        }

        // Step 8: Register Verified Live Element & Return Match
        RefRegistry.shared.registerLiveElement(refId: locator.refId, element: currentElement)
        return VerificationOutcome.match(refId: locator.refId, digest: locator.canonicalTargetString)
    }
}
#endif
