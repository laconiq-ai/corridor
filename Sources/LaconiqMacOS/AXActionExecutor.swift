#if os(macOS)
import Foundation
import ApplicationServices
import AppKit
import CoreGraphics
import LaconiqCore

/// Native macOS Accessibility action executor enforcing 3-mode enterprise desktop safety:
/// - `background`: zero window activation, zero focus stealing, zero `CGEvent` synthesis (`AXPress`/`kAXValueAttribute` only).
/// - `handover`: consented short shared-desktop handover with physical HID quiet-window check, PID-targeted `postToPid`,
///   and immediate abort (without re-activating!) if focus drifts or human input occurs.
/// - `isolated`: dedicated Mac / macOS user session / VM execution with PID-targeted `postToPid` and foreground verification.
public final class AXActionExecutor: @unchecked Sendable {
    public static let shared = AXActionExecutor()

    /// Safety guardrail: physical keyboard injection stays off unless this launch enables typing.
    public var allowPhysicalKeyboard: Bool

    /// Active enterprise interaction mode (`background` default in CLI/MCP/remote launches).
    public var interactionMode: DesktopInteractionMode

    /// Shared handover consent store consulted in `.handover` mode.
    public var handoverConsentStore: HandoverConsentStore?

    /// Logical session ID consulted during handover arbitration.
    public var activeSessionId: String = "default"

    /// Minimum quiet window (seconds) of zero physical human HID activity before `.handover` may activate or type.
    public var humanQuietWindowSeconds: Double = 0.8

    public init(
        allowPhysicalKeyboard: Bool = false,
        interactionMode: DesktopInteractionMode = .background,
        handoverConsentStore: HandoverConsentStore? = nil
    ) {
        self.allowPhysicalKeyboard = allowPhysicalKeyboard
        self.interactionMode = interactionMode
        self.handoverConsentStore = handoverConsentStore
    }

    // MARK: - Native Click / Press (Background-Safe, Zero Mouse Fallback, Zero Activation)

    public func performClick(element: AXUIElement, locator: ElementLocator) throws -> ActionExecutionResult {
        let startTime = CFAbsoluteTimeGetCurrent()
        let priorFrontPid = NSWorkspace.shared.frontmostApplication?.processIdentifier

        // 1. Try native AXPress action (never calls NSRunningApplication.activate!)
        let pressResult = AXUIElementPerformAction(element, kAXPressAction as CFString)
        if pressResult == .success {
            let postFrontPid = NSWorkspace.shared.frontmostApplication?.processIdentifier
            let focusPreserved = (priorFrontPid == nil || priorFrontPid == locator.targetPid || postFrontPid == priorFrontPid)
            let duration = (CFAbsoluteTimeGetCurrent() - startTime) * 1000.0
            return ActionExecutionResult(
                outcome: .confirmed,
                action: "click",
                targetRefId: locator.refId,
                message: "Clicked element '\(locator.refId)' via native AXPress action.",
                isRetryable: false,
                sideEffectState: "confirmed",
                durationMs: duration,
                metadata: [
                    "actionType": "AXPress",
                    "role": locator.role,
                    "interactionMode": interactionMode.rawValue,
                    "focusPreserved": String(focusPreserved)
                ]
            )
        }

        // 2. Try native AXConfirm action
        let confirmResult = AXUIElementPerformAction(element, "AXConfirm" as CFString)
        if confirmResult == .success {
            let postFrontPid = NSWorkspace.shared.frontmostApplication?.processIdentifier
            let focusPreserved = (priorFrontPid == nil || priorFrontPid == locator.targetPid || postFrontPid == priorFrontPid)
            let duration = (CFAbsoluteTimeGetCurrent() - startTime) * 1000.0
            return ActionExecutionResult(
                outcome: .confirmed,
                action: "click",
                targetRefId: locator.refId,
                message: "Clicked element '\(locator.refId)' via native AXConfirm action.",
                isRetryable: false,
                sideEffectState: "confirmed",
                durationMs: duration,
                metadata: [
                    "actionType": "AXConfirm",
                    "role": locator.role,
                    "interactionMode": interactionMode.rawValue,
                    "focusPreserved": String(focusPreserved)
                ]
            )
        }

        // 3. ZERO coordinate-based pointer fallback - refuse immediately.
        throw DriverError.unsupportedInputMode(
            action: "click",
            reason: "Element '\(locator.refId)' (role: \(locator.role)) does not support native AXPress (AXError \(pressResult.rawValue)) or AXConfirm (AXError \(confirmResult.rawValue)). Coordinate-based pointer events are eliminated by safety policy."
        )
    }

    // MARK: - Native Set Value (Background-Safe, Zero Activation, Zero Secret Echo)

    public func performSetValue(element: AXUIElement, locator: ElementLocator, value: String) throws -> ActionExecutionResult {
        let startTime = CFAbsoluteTimeGetCurrent()
        let priorFrontPid = NSWorkspace.shared.frontmostApplication?.processIdentifier

        let result = AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, value as CFTypeRef)
        let duration = (CFAbsoluteTimeGetCurrent() - startTime) * 1000.0

        if result == .success {
            let postFrontPid = NSWorkspace.shared.frontmostApplication?.processIdentifier
            let focusPreserved = (priorFrontPid == nil || priorFrontPid == locator.targetPid || postFrontPid == priorFrontPid)
            return ActionExecutionResult(
                outcome: .confirmed,
                action: "set-value",
                targetRefId: locator.refId,
                message: "Successfully set value on element '\(locator.refId)'.",
                isRetryable: false,
                sideEffectState: "confirmed",
                durationMs: duration,
                metadata: [
                    "refId": locator.refId,
                    "role": locator.role,
                    "interactionMode": interactionMode.rawValue,
                    "focusPreserved": String(focusPreserved)
                ]
            )
        }

        throw DriverError.actionExecutionFailed(
            action: "set-value",
            reason: "Failed to set accessibility value attribute on '\(locator.refId)' (AXError: \(result.rawValue))."
        )
    }

    // MARK: - Native Focus (Blocked in Background Mode)

    public func performFocus(element: AXUIElement, locator: ElementLocator) throws -> ActionExecutionResult {
        if interactionMode == .background {
            throw DriverError.sharedInputRequiresHandover(
                action: "focus",
                reason: "Active interaction mode is 'background', which never shifts focus or steals the active window."
            )
        }

        if interactionMode == .handover {
            try assertHandoverPreconditions(
                action: "focus",
                targetPid: locator.targetPid,
                targetBundleId: locator.bundleId,
                targetAppName: nil,
                targetWindowId: locator.windowId
            )
        }

        let startTime = CFAbsoluteTimeGetCurrent()
        let result = AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        let duration = (CFAbsoluteTimeGetCurrent() - startTime) * 1000.0

        if result == .success {
            return ActionExecutionResult(
                outcome: .confirmed,
                action: "focus",
                targetRefId: locator.refId,
                message: "Element '\(locator.refId)' focused successfully.",
                isRetryable: false,
                sideEffectState: "confirmed",
                durationMs: duration,
                metadata: ["refId": locator.refId, "role": locator.role, "interactionMode": interactionMode.rawValue]
            )
        }

        throw DriverError.actionExecutionFailed(
            action: "focus",
            reason: "Failed to set focus attribute on '\(locator.refId)' (AXError: \(result.rawValue))."
        )
    }

    // MARK: - Type (3-Mode Arbitrated + PID-Targeted Keystrokes + Focus/HID Interruption Guard)

    public func performType(element: AXUIElement, locator: ElementLocator, text: String, options: TypeOptions) throws -> ActionExecutionResult {
        if interactionMode == .background {
            throw DriverError.sharedInputRequiresHandover(
                action: "type",
                reason: "Active interaction mode is 'background', which guarantees zero focus changes and zero keyboard injection."
            )
        }

        guard allowPhysicalKeyboard else {
            throw DriverError.pilotKeyboardDisabled(
                action: "type",
                reason: "This launch does not have typing enabled."
            )
        }

        if interactionMode == .handover {
            try assertHandoverPreconditions(
                action: "type",
                targetPid: locator.targetPid,
                targetBundleId: locator.bundleId,
                targetAppName: nil,
                targetWindowId: locator.windowId
            )
        }

        // Controlled single activation at turn start (never re-activated mid-typing if focus drifts!)
        try activateTargetOnceAndVerifyFrontmost(
            action: "type",
            targetPid: locator.targetPid,
            targetWindowTitle: nil,
            isHandover: interactionMode == .handover
        )

        let turnStartUptime = ProcessInfo.processInfo.systemUptime
        _ = AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        usleep(35_000)

        if options.clearExisting {
            if interactionMode == .handover {
                try assertHandoverUninterrupted(
                    action: "type",
                    targetPid: locator.targetPid,
                    targetBundleId: locator.bundleId,
                    targetWindowId: locator.windowId,
                    turnStartUptime: turnStartUptime
                )
            }
            let clearResult = AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, "" as CFTypeRef)
            if clearResult != .success {
                throw DriverError.actionExecutionFailed(
                    action: "type",
                    reason: "Failed to clear existing text on '\(locator.refId)' (AXError: \(clearResult.rawValue))."
                )
            }
        }

        // Use .privateState + postToPid(targetPid) so synthetic keystrokes target ONLY targetPid
        // (never global .cghidEventTap broadcast!) and never pollute .hidSystemState physical idle counters!
        let source = CGEventSource(stateID: .privateState)
        for char in text {
            if interactionMode == .handover {
                try assertHandoverUninterrupted(
                    action: "type",
                    targetPid: locator.targetPid,
                    targetBundleId: locator.bundleId,
                    targetWindowId: locator.windowId,
                    turnStartUptime: turnStartUptime
                )
            } else {
                guard NSWorkspace.shared.frontmostApplication?.processIdentifier == locator.targetPid else {
                    throw DriverError.targetVerificationFailed(
                        reason: "Target PID \(locator.targetPid) lost foreground focus during typing."
                    )
                }
            }

            let utf16Chars = Array(String(char).utf16)
            guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
                  let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) else {
                continue
            }
            keyDown.keyboardSetUnicodeString(stringLength: utf16Chars.count, unicodeString: utf16Chars)
            keyUp.keyboardSetUnicodeString(stringLength: utf16Chars.count, unicodeString: utf16Chars)
            keyDown.postToPid(locator.targetPid)
            keyUp.postToPid(locator.targetPid)
            usleep(useconds_t(options.typingIntervalMs * 1000.0))
        }

        return ActionExecutionResult(
            outcome: .acknowledged,
            action: "type",
            targetRefId: locator.refId,
            message: "Dispatched typed text to element '\(locator.refId)' via PID-targeted input.",
            isRetryable: false,
            sideEffectState: "acknowledged",
            metadata: [
                "interactionMode": interactionMode.rawValue,
                "delivery": "postToPid"
            ]
        )
    }

    // MARK: - Press Key Combo (3-Mode Arbitrated & PID-Targeted)

    public func performPress(combo: KeyCombo, targetApp: ResolvedApp, targetWindow: WindowInfo?) throws -> ActionExecutionResult {
        if interactionMode == .background {
            throw DriverError.sharedInputRequiresHandover(
                action: "press",
                reason: "Active interaction mode is 'background', which guarantees zero focus changes and zero keyboard injection."
            )
        }

        guard allowPhysicalKeyboard else {
            throw DriverError.pilotKeyboardDisabled(
                action: "press",
                reason: "This launch does not have typing enabled."
            )
        }

        if combo.isDestructive || isBlockedShortcut(combo) {
            throw DriverError.destructiveShortcutBlocked(combo: combo.rawString)
        }

        if interactionMode == .handover {
            try assertHandoverPreconditions(
                action: "press",
                targetPid: targetApp.pid,
                targetBundleId: targetApp.bundleId,
                targetAppName: targetApp.name,
                targetWindowId: targetWindow?.id
            )
        }

        try activateTargetOnceAndVerifyFrontmost(
            action: "press",
            targetPid: targetApp.pid,
            targetWindowTitle: targetWindow?.title,
            isHandover: interactionMode == .handover
        )
        let turnStartUptime = ProcessInfo.processInfo.systemUptime

        if interactionMode == .handover {
            try assertHandoverUninterrupted(
                action: "press",
                targetPid: targetApp.pid,
                targetBundleId: targetApp.bundleId,
                targetWindowId: targetWindow?.id,
                turnStartUptime: turnStartUptime
            )
        }

        guard let keyCode = mapKeyToVirtualKeyCode(combo.key) else {
            throw DriverError.invalidKeyCombo(combo.rawString, reason: "Unrecognized virtual key: '\(combo.key)'")
        }

        var flags: CGEventFlags = []
        if combo.modifiers.contains(.command) { flags.insert(.maskCommand) }
        if combo.modifiers.contains(.shift) { flags.insert(.maskShift) }
        if combo.modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if combo.modifiers.contains(.control) { flags.insert(.maskControl) }

        let source = CGEventSource(stateID: .privateState)
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            throw DriverError.actionExecutionFailed(action: "press", reason: "Failed to create CGEvent keyboard events.")
        }

        keyDown.flags = flags
        keyUp.flags = flags

        keyDown.postToPid(targetApp.pid)
        keyUp.postToPid(targetApp.pid)

        return ActionExecutionResult(
            outcome: .acknowledged,
            action: "press",
            message: "Dispatched key combination '\(combo.rawString)' to target application '\(targetApp.name)' (PID \(targetApp.pid)).",
            isRetryable: false,
            sideEffectState: "acknowledged",
            metadata: [
                "interactionMode": interactionMode.rawValue,
                "delivery": "postToPid"
            ]
        )
    }

    // MARK: - Handover & Physical HID Arbitration Helpers

    private var effectiveHumanQuietWindowSeconds: Double {
        if let raw = ProcessInfo.processInfo.environment["CORRIDOR_HANDOVER_IDLE_MS"],
           let ms = Double(raw), ms >= 0 {
            return ms / 1000.0
        }
        return humanQuietWindowSeconds
    }

    private func minimumPhysicalHIDIdleSeconds() -> Double {
        let types: [CGEventType] = [
            .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .mouseMoved, .scrollWheel
        ]
        var minIdle = Double.greatestFiniteMagnitude
        for eventType in types {
            let idle = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: eventType)
            if idle >= 0 && idle < minIdle {
                minIdle = idle
            }
        }
        return minIdle
    }

    private func minimumPhysicalKeyOrClickIdleSeconds() -> Double {
        let types: [CGEventType] = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        var minIdle = Double.greatestFiniteMagnitude
        for eventType in types {
            let idle = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: eventType)
            if idle >= 0 && idle < minIdle {
                minIdle = idle
            }
        }
        return minIdle
    }

    private func assertHandoverPreconditions(
        action: String,
        targetPid: Int32,
        targetBundleId: String?,
        targetAppName: String?,
        targetWindowId: String?
    ) throws {
        guard let store = handoverConsentStore else {
            let label = targetAppName ?? targetBundleId ?? "PID \(targetPid)"
            throw DriverError.handoverConsentRequired(
                action: action,
                app: label,
                reason: "Handover consent store is not configured."
            )
        }
        do {
            _ = try store.requireMatchingActiveGrant(
                sessionId: activeSessionId,
                targetPid: targetPid,
                targetBundleId: targetBundleId,
                targetAppName: targetAppName ?? NSRunningApplication(processIdentifier: targetPid)?.localizedName,
                targetWindowId: targetWindowId,
                action: action
            )
        } catch ServiceError.handoverConsentRequired(let act, let app, let reason) {
            throw DriverError.handoverConsentRequired(action: act, app: app, reason: reason)
        } catch ServiceError.handoverInterrupted(let act, let reason) {
            throw DriverError.handoverInterrupted(action: act, reason: reason)
        }

        let quietNeeded = effectiveHumanQuietWindowSeconds
        if quietNeeded > 0 {
            let idle = minimumPhysicalHIDIdleSeconds()
            if idle < quietNeeded {
                throw DriverError.userInputActive(
                    action: action,
                    reason: String(format: "Physical human input detected %.0fms ago (quiet threshold %.0fms).", idle * 1000.0, quietNeeded * 1000.0)
                )
            }
        }
    }

    private func activateTargetOnceAndVerifyFrontmost(
        action: String,
        targetPid: Int32,
        targetWindowTitle: String?,
        isHandover: Bool
    ) throws {
        if let targetApp = NSRunningApplication(processIdentifier: targetPid) {
            if !targetApp.isActive {
                if isHandover {
                    _ = targetApp.activate(options: [.activateAllWindows])
                } else {
                    _ = targetApp.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
                }
                usleep(120_000)
            }
        }

        guard let frontmost = NSWorkspace.shared.frontmostApplication else {
            throw DriverError.targetVerificationFailed(reason: "No frontmost application detected on system.")
        }
        guard frontmost.processIdentifier == targetPid, frontmost.isActive else {
            let actualName = frontmost.localizedName ?? "PID \(frontmost.processIdentifier)"
            if isHandover {
                throw DriverError.handoverInterrupted(
                    action: action,
                    reason: "Target PID \(targetPid) is not frontmost (active app is '\(actualName)' PID \(frontmost.processIdentifier)). Refusing to force focus steal."
                )
            }
            throw DriverError.targetVerificationFailed(
                reason: "Target PID \(targetPid) is not the frontmost active application (active application is '\(actualName)' PID \(frontmost.processIdentifier))."
            )
        }

        if let expectedTitle = targetWindowTitle, !expectedTitle.isEmpty {
            let appElement = AXUIElementCreateApplication(targetPid)
            var focusedWindowRef: CFTypeRef?
            let winRes = AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedWindowRef)
            guard winRes == .success, let focusedWindow = focusedWindowRef else {
                throw DriverError.targetVerificationFailed(
                    reason: "Target window verification failed: target application has no focused window."
                )
            }
            var titleRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(focusedWindow as! AXUIElement, kAXTitleAttribute as CFString, &titleRef) == .success,
               let title = titleRef as? String, title != expectedTitle {
                throw DriverError.targetVerificationFailed(
                    reason: "Target window title mismatch: expected '\(expectedTitle)' but active window is '\(title)'."
                )
            }
        }
    }

    private func assertHandoverUninterrupted(
        action: String,
        targetPid: Int32,
        targetBundleId: String?,
        targetWindowId: String?,
        turnStartUptime: Double
    ) throws {
        if let store = handoverConsentStore {
            do {
                _ = try store.requireMatchingActiveGrant(
                    sessionId: activeSessionId,
                    targetPid: targetPid,
                    targetBundleId: targetBundleId,
                    targetAppName: NSRunningApplication(processIdentifier: targetPid)?.localizedName,
                    targetWindowId: targetWindowId,
                    action: action
                )
            } catch {
                throw DriverError.handoverInterrupted(
                    action: action,
                    reason: "Handover grant was revoked or expired during execution."
                )
            }
        }

        guard let frontmost = NSWorkspace.shared.frontmostApplication,
              frontmost.processIdentifier == targetPid,
              frontmost.isActive else {
            let currentName = NSWorkspace.shared.frontmostApplication?.localizedName ?? "another application"
            throw DriverError.handoverInterrupted(
                action: action,
                reason: "Foreground focus moved to '\(currentName)'; aborted immediately without re-activating target window."
            )
        }

        let elapsed = max(0.0, ProcessInfo.processInfo.systemUptime - turnStartUptime)
        if effectiveHumanQuietWindowSeconds > 0 {
            let idle = minimumPhysicalKeyOrClickIdleSeconds()
            if idle < elapsed {
                throw DriverError.handoverInterrupted(
                    action: action,
                    reason: "Physical human keystroke or mouse click occurred during handover; aborted immediately."
                )
            }
        }
    }

    // MARK: - Validation & Key Mapping

    public func isBlockedShortcut(_ combo: KeyCombo) -> Bool {
        if combo.isDestructive { return true }
        let k = combo.key.lowercased()
        let mods = combo.modifiers
        if mods.contains(.command) && (k == "q" || k == "w") { return true }
        if mods.contains(.command) && mods.contains(.option) && (k == "esc" || k == "escape") { return true }
        if mods.contains(.control) && mods.contains(.command) && k == "q" { return true }
        if mods.contains(.control) && mods.contains(.option) && (k == "delete" || k == "backspace") { return true }
        return false
    }

    public func mapKeyToVirtualKeyCode(_ key: String) -> CGKeyCode? {
        switch key.lowercased() {
        case "return", "enter": return 36
        case "tab": return 48
        case "space": return 49
        case "delete", "backspace": return 51
        case "escape", "esc": return 53
        case "up": return 126
        case "down": return 125
        case "left": return 123
        case "right": return 124
        case "a": return 0; case "b": return 11; case "c": return 8; case "d": return 2
        case "e": return 14; case "f": return 3; case "g": return 5; case "h": return 4
        case "i": return 34; case "j": return 38; case "k": return 40; case "l": return 37
        case "m": return 46; case "n": return 45; case "o": return 31; case "p": return 35
        case "q": return 12; case "r": return 15; case "s": return 1; case "t": return 17
        case "u": return 32; case "v": return 9; case "w": return 13; case "x": return 7
        case "y": return 16; case "z": return 6
        case "1": return 18; case "2": return 19; case "3": return 20; case "4": return 21
        case "5": return 23; case "6": return 22; case "7": return 26; case "8": return 28
        case "9": return 25; case "0": return 29
        default: return nil
        }
    }
}
#endif
