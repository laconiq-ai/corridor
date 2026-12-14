#if os(macOS)
import Foundation
import ApplicationServices
import AppKit
import CoreGraphics
import LaconiqCore

public enum ActionError: Error, LocalizedError {
    case elementNotFound(String)
    case actionFailed(String)
    case invalidKeyCombo(String)
    case notSupported

    public var errorDescription: String? {
        switch self {
        case .elementNotFound(let ref):
            return "Element with reference ID '\(ref)' not found. UI may have shifted; capture a fresh snapshot."
        case .actionFailed(let reason):
            return "Action execution failed: \(reason)"
        case .invalidKeyCombo(let combo):
            return "Unrecognized key combo: '\(combo)'"
        case .notSupported:
            return "Requested operation is not supported by this element."
        }
    }
}

public final class ActionBridge {
    public static let shared = ActionBridge()

    private init() {}

    // MARK: - Click Action

    public func click(refId: String, headed: Bool = false) -> Result<String, ActionError> {
        guard let element = RefRegistry.shared.resolve(refId: refId) else {
            return .failure(.elementNotFound(refId))
        }

        // 1. Try native AXPress action
        let result = AXUIElementPerformAction(element, kAXPressAction as CFString)
        if result == .success {
            return .success("Clicked element \(refId) via AXPress action.")
        }

        // 2. Try native AXConfirm action
        let confirmResult = AXUIElementPerformAction(element, "AXConfirm" as CFString)
        if confirmResult == .success {
            return .success("Clicked element \(refId) via AXConfirm action.")
        }

        // ZERO mouse click fallback - strictly eliminated by security policy
        return .failure(.actionFailed("Element does not support native AXPress or AXConfirm action. Coordinate-based pointer clicks are eliminated by security policy."))
    }

    // MARK: - Set Value Action

    public func setValue(refId: String, value: String) -> Result<String, ActionError> {
        guard let element = RefRegistry.shared.resolve(refId: refId) else {
            return .failure(.elementNotFound(refId))
        }

        let result = AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, value as CFTypeRef)
        if result == .success {
            // Privacy protection: never echo entered value or secrets
            return .success("Set value of element \(refId).")
        }
        return .failure(.actionFailed("Failed to set value attribute (AXError: \(result.rawValue))."))
    }

    // MARK: - Type Text Action

    public func type(refId: String, text: String) -> Result<String, ActionError> {
        guard AXActionExecutor.shared.allowPhysicalKeyboard else {
            return .failure(.actionFailed("Typing is off on this launch. Next: start corridor mcp, where typing is on, or pass --enable-keyboard. set-value writes the accessibility value without keystrokes."))
        }

        guard let element = RefRegistry.shared.resolve(refId: refId) else {
            return .failure(.elementNotFound(refId))
        }

        // Set focus first
        _ = AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        usleep(50_000)

        // Send keystrokes
        let source = CGEventSource(stateID: .hidSystemState)
        for char in text {
            let utf16Chars = Array(String(char).utf16)
            guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
                  let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) else {
                continue
            }

            keyDown.keyboardSetUnicodeString(stringLength: utf16Chars.count, unicodeString: utf16Chars)
            keyUp.keyboardSetUnicodeString(stringLength: utf16Chars.count, unicodeString: utf16Chars)

            keyDown.post(tap: .cghidEventTap)
            keyUp.post(tap: .cghidEventTap)
            usleep(15_000)
        }

        return .success("Typed text into element \(refId).")
    }

    // MARK: - Press Key Combinations

    public func press(keyCombo: String) -> Result<String, ActionError> {
        guard AXActionExecutor.shared.allowPhysicalKeyboard else {
            return .failure(.actionFailed("Typing is off on this launch. Next: start corridor mcp, where typing is on, or pass --enable-keyboard."))
        }

        guard let combo = try? KeyCombo.parse(keyCombo) else {
            return .failure(.invalidKeyCombo(keyCombo))
        }

        if combo.isDestructive || AXActionExecutor.shared.isBlockedShortcut(combo) {
            return .failure(.actionFailed("Destructive shortcut blocked by security policy: '\(keyCombo)'"))
        }

        guard let keyCode = AXActionExecutor.shared.mapKeyToVirtualKeyCode(combo.key) else {
            return .failure(.invalidKeyCombo("Unknown key: '\(combo.key)'"))
        }

        var flags: CGEventFlags = []
        if combo.modifiers.contains(.command) { flags.insert(.maskCommand) }
        if combo.modifiers.contains(.shift) { flags.insert(.maskShift) }
        if combo.modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if combo.modifiers.contains(.control) { flags.insert(.maskControl) }

        let source = CGEventSource(stateID: .hidSystemState)
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            return .failure(.actionFailed("Failed to create keyboard events."))
        }

        keyDown.flags = flags
        keyUp.flags = flags

        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)

        return .success("Pressed key combo: \(keyCombo).")
    }

    // MARK: - Focus Action

    public func focus(refId: String) -> Result<String, ActionError> {
        guard let element = RefRegistry.shared.resolve(refId: refId) else {
            return .failure(.elementNotFound(refId))
        }

        let result = AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        if result == .success {
            return .success("Focused element \(refId).")
        }
        return .failure(.actionFailed("Failed to set focus on element (AXError: \(result.rawValue))."))
    }
}
#endif
