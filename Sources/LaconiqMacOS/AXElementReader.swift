#if os(macOS)
import Foundation
import ApplicationServices
import AppKit
import CoreGraphics
import LaconiqCore

/// High-performance, bounded macOS Accessibility tree reader with source-level credential masking
public final class AXElementReader: Sendable {
    public static let shared = AXElementReader()

    public static let credentialKeywords: Set<String> = [
        "password", "passcode", "secret", "token", "ssn", "api_key", "apikey", "api-key", "api key",
        "pin", "credential", "social security", "social_security"
    ]

    public init() {}

    // MARK: - Security Inspection

    /// Evaluates whether an element represents a secure field or sensitive credential.
    /// This check occurs PRIOR to any attempt to read kAXValueAttribute from the OS.
    public func isSecureField(
        role: String?,
        subrole: String?,
        identifier: String?,
        desc: String?,
        title: String?,
        roleDesc: String?
    ) -> Bool {
        if role == "AXSecureTextField" || subrole == "AXSecureTextField" {
            return true
        }

        let combined = [identifier, desc, title, roleDesc]
            .compactMap { $0?.lowercased() }
            .joined(separator: " ")

        // Normalize delimiters (hyphens and underscores) into spaces
        let normalized = combined
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")

        return Self.credentialKeywords.contains { kw in
            let normalizedKw = kw
                .replacingOccurrences(of: "-", with: " ")
                .replacingOccurrences(of: "_", with: " ")
            return normalized.contains(normalizedKw) || combined.contains(kw)
        }
    }

    // MARK: - Snapshot Capture

    public func captureSnapshot(
        app: ResolvedApp,
        options: SnapshotOptions,
        snapshotId: String
    ) throws -> (snapshot: SnapshotResult, locators: [ElementLocator], elementMap: [String: AXUIElement]) {
        let appElement = AXUIElementCreateApplication(app.pid)

        // Set AX messaging timeout (2.0s) to prevent hangs
        _ = AXUIElementSetMessagingTimeout(appElement, 2.0)

        // Enable enhanced accessibility for Chromium/Electron web views
        _ = AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        _ = AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)

        var elementCounter = 0
        var locators: [ElementLocator] = []
        var elementMap: [String: AXUIElement] = [:]

        let effectiveMaxDepth = min(max(options.maxDepth, 1), SnapshotOptions.maxDepthCap)
        let effectiveMaxElements = options.maxElementCount
        let maxStrLen = options.maxStringLength

        // Determine root element: specific window if requested, else focused/main window or app
        var rootElementToWalk = appElement
        var initialWindowId: String? = nil

        if let targetWinId = options.targetWindowId {
            if let windowElement = findWindowElement(appElement: appElement, targetWindowId: targetWinId) {
                rootElementToWalk = windowElement
                initialWindowId = targetWinId
            } else {
                throw DriverError.windowNotFound(windowId: targetWinId)
            }
        }

        guard let rootNode = walkElement(
            element: rootElementToWalk,
            app: app,
            snapshotId: snapshotId,
            currentWindowId: initialWindowId,
            path: [],
            counter: &elementCounter,
            elementMap: &elementMap,
            locators: &locators,
            depth: 0,
            maxDepth: effectiveMaxDepth,
            maxElements: effectiveMaxElements,
            maxStringLength: maxStrLen,
            includeBounds: options.includeBounds,
            skeleton: options.skeleton
        ) else {
            throw DriverError.internalError(message: "Failed to construct accessibility tree for application '\(app.name)' (PID: \(app.pid)).")
        }

        let snapshotResult = SnapshotResult(
            snapshotId: snapshotId,
            appName: app.name,
            pid: app.pid,
            elementCount: elementCounter,
            tree: rootNode
        )

        return (snapshot: snapshotResult, locators: locators, elementMap: elementMap)
    }

    // MARK: - Recursive Traversal with Hard Limits & Zero-Leak Masking

    private func walkElement(
        element: AXUIElement,
        app: ResolvedApp,
        snapshotId: String,
        currentWindowId: String?,
        path: [Int],
        counter: inout Int,
        elementMap: inout [String: AXUIElement],
        locators: inout [ElementLocator],
        depth: Int,
        maxDepth: Int,
        maxElements: Int,
        maxStringLength: Int,
        includeBounds: Bool,
        skeleton: Bool
    ) -> UIElementNode? {
        guard depth <= maxDepth else { return nil }
        guard counter < maxElements else { return nil }

        // 1. Read metadata attributes FIRST (Never read kAXValueAttribute yet)
        let role: String = copyAttribute(element, kAXRoleAttribute) ?? "AXUnknown"
        let subrole: String? = copyAttribute(element, kAXSubroleAttribute)
        let rawIdentifier: String? = copyAttribute(element, kAXIdentifierAttribute)
        let rawDesc: String? = copyAttribute(element, kAXDescriptionAttribute)
        let rawTitle: String? = copyAttribute(element, kAXTitleAttribute)
        let rawRoleDesc: String? = copyAttribute(element, kAXRoleDescriptionAttribute)

        // 2. Determine Window Identity if encountering AXWindow
        var windowId = currentWindowId
        if role == "AXWindow" && windowId == nil {
            windowId = getWindowIdentifier(element)
        }

        // 3. Security Inspection: Check if element is a secure text field or credential field
        let isSecure = isSecureField(
            role: role,
            subrole: subrole,
            identifier: rawIdentifier,
            desc: rawDesc,
            title: rawTitle,
            roleDesc: rawRoleDesc
        )

        // 4. Safe Value Ingestion: NEVER read kAXValueAttribute for secure fields
        let valueStr: String?
        if isSecure {
            valueStr = "[PROTECTED_SECURE_FIELD]"
        } else {
            // Safe to copy value attribute
            if let strVal: String = copyAttribute(element, kAXValueAttribute) {
                valueStr = truncate(strVal, maxLength: maxStringLength)
            } else if let numVal: NSNumber = copyAttribute(element, kAXValueAttribute) {
                valueStr = numVal.stringValue
            } else {
                valueStr = nil
            }
        }

        // 5. Truncate text attributes
        let title = truncate(rawTitle, maxLength: maxStringLength)
        let desc = truncate(rawDesc, maxLength: maxStringLength)
        let identifier = truncate(rawIdentifier, maxLength: maxStringLength)

        // 6. Geometry & State
        let isEnabled: Bool = copyAttribute(element, kAXEnabledAttribute) ?? true
        let isFocused: Bool = copyAttribute(element, kAXFocusedAttribute) ?? false
        let actions = copyActionNames(element)

        var bounds: WindowBounds? = nil
        if includeBounds {
            if let pos = getPosition(element), let size = getSize(element) {
                bounds = WindowBounds(
                    x: Double(pos.x),
                    y: Double(pos.y),
                    width: Double(size.width),
                    height: Double(size.height)
                )
            }
        }

        // 7. Register Element & Generate Structural Locator
        counter += 1
        let refId = "@\(snapshotId):e\(counter)"
        elementMap[refId] = element

        let titleHash = computeTitleHash(rawTitle)

        let effectiveRootKind: ElementRootKind
        if windowId != nil && (role != "AXWindow" || currentWindowId != nil) {
            effectiveRootKind = .window
        } else if role == "AXWindow" && currentWindowId != nil {
            effectiveRootKind = .window
        } else {
            effectiveRootKind = .application
        }

        let locator = ElementLocator(
            refId: refId,
            targetPid: app.pid,
            bundleId: app.bundleId,
            processStartTime: app.processStartTime,
            windowId: windowId,
            rootKind: effectiveRootKind,
            pathIndices: path,
            role: role,
            subrole: subrole,
            identifier: identifier,
            titleHash: titleHash,
            isSecure: isSecure
        )
        locators.append(locator)

        // 8. Child Traversal
        var childNodes: [UIElementNode] = []
        if counter < maxElements, depth < maxDepth {
            if let children: [AXUIElement] = copyAttribute(element, kAXChildrenAttribute) {
                for (idx, child) in children.enumerated() {
                    if counter >= maxElements { break }
                    let nextPath: [Int]
                    if role == "AXWindow" && currentWindowId == nil {
                        // Reset path to be relative to the window origin for window descendants
                        nextPath = [idx]
                    } else {
                        nextPath = path + [idx]
                    }
                    if let childNode = walkElement(
                        element: child,
                        app: app,
                        snapshotId: snapshotId,
                        currentWindowId: windowId,
                        path: nextPath,
                        counter: &counter,
                        elementMap: &elementMap,
                        locators: &locators,
                        depth: depth + 1,
                        maxDepth: maxDepth,
                        maxElements: maxElements,
                        maxStringLength: maxStringLength,
                        includeBounds: includeBounds,
                        skeleton: skeleton
                    ) {
                        childNodes.append(childNode)
                    }
                }
            }
        }

        // 9. Skeleton Pruning: skip uninformative empty groups
        if skeleton && depth > 1 && actions.isEmpty && childNodes.isEmpty &&
           (title == nil || title!.isEmpty) && (valueStr == nil || valueStr!.isEmpty) {
            if role == "AXGroup" || role == "AXGenericElement" {
                return nil
            }
        }

        return UIElementNode(
            refId: refId,
            role: role,
            subrole: subrole,
            title: title,
            value: valueStr,
            desc: desc,
            identifier: identifier,
            bounds: bounds,
            isEnabled: isEnabled,
            isFocused: isFocused,
            actions: actions,
            children: childNodes
        )
    }

    // MARK: - Navigation by Structural Path Indices

    /// Steps through the accessibility hierarchy using the pathIndices recorded in an ElementLocator.
    public func resolveElementByPath(root: AXUIElement, path: [Int]) -> AXUIElement? {
        var current = root
        for idx in path {
            guard let children: [AXUIElement] = copyAttribute(current, kAXChildrenAttribute),
                  idx >= 0 && idx < children.count else {
                return nil
            }
            current = children[idx]
        }
        return current
    }

    // MARK: - Attribute Helpers

    public func copyAttribute<T>(_ element: AXUIElement, _ attribute: String) -> T? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard result == .success, let val = value as? T else { return nil }
        return val
    }

    public func copyActionNames(_ element: AXUIElement) -> [String] {
        var actionsRef: CFArray?
        guard AXUIElementCopyActionNames(element, &actionsRef) == .success,
              let actions = actionsRef as? [String] else {
            return []
        }
        return actions
    }

    public func getPosition(_ element: AXUIElement) -> CGPoint? {
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &value) == .success,
           let val = value, CFGetTypeID(val) == AXValueGetTypeID() {
            var point = CGPoint.zero
            if AXValueGetValue(val as! AXValue, .cgPoint, &point) {
                return point
            }
        }
        return nil
    }

    public func getSize(_ element: AXUIElement) -> CGSize? {
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &value) == .success,
           let val = value, CFGetTypeID(val) == AXValueGetTypeID() {
            var size = CGSize.zero
            if AXValueGetValue(val as! AXValue, .cgSize, &size) {
                return size
            }
        }
        return nil
    }

    public func computeTitleHash(_ title: String?) -> String? {
        guard let title = title, !title.isEmpty else { return nil }
        var hash: UInt64 = 5381
        for byte in title.utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        return String(format: "%016llx", hash)
    }

    public func truncate(_ str: String?, maxLength: Int) -> String? {
        guard let str = str else { return nil }
        return str.count <= maxLength ? str : String(str.prefix(maxLength))
    }

    private func findWindowElement(appElement: AXUIElement, targetWindowId: String) -> AXUIElement? {
        guard let windows: [AXUIElement] = copyAttribute(appElement, kAXWindowsAttribute) else {
            return nil
        }
        for win in windows {
            if getWindowIdentifier(win) == targetWindowId {
                return win
            }
        }
        return nil
    }

    public func getWindowIdentifier(_ windowElement: AXUIElement) -> String {
        var winId: CGWindowID = 0
        if AXUIElementGetWindow(windowElement, &winId) == .success && winId > 0 {
            return "w-\(winId)"
        }
        if let title: String = copyAttribute(windowElement, kAXTitleAttribute), !title.isEmpty {
            return "w-title-\(computeTitleHash(title) ?? "unknown")"
        }
        return "w-default"
    }
}

@_silgen_name("_AXUIElementGetWindow")
func AXUIElementGetWindow(_ element: AXUIElement, _ identifier: UnsafeMutablePointer<CGWindowID>) -> AXError
#endif
