import Foundation
import LaconiqCore

// MARK: - Recorded Action

public struct RecordedAction: Equatable, Sendable {
    public let action: String
    public let refId: String?
    public let payload: String?

    public init(action: String, refId: String? = nil, payload: String? = nil) {
        self.action = action
        self.refId = refId
        self.payload = payload
    }
}

// MARK: - Simulated Element Node

public final class MockElementNode: @unchecked Sendable {
    public var id: String
    public var role: String
    public var subrole: String?
    public var title: String?
    public var value: String?
    public var desc: String?
    public var bounds: WindowBounds
    public var isEnabled: Bool
    public var isFocused: Bool
    public var isSecure: Bool
    public var actions: [String]
    public var children: [MockElementNode]
    public var onClick: (() -> Void)?
    public var onSetValue: ((String) -> Void)?

    public init(
        id: String,
        role: String,
        subrole: String? = nil,
        title: String? = nil,
        value: String? = nil,
        desc: String? = nil,
        bounds: WindowBounds = .zero,
        isEnabled: Bool = true,
        isFocused: Bool = false,
        isSecure: Bool = false,
        actions: [String] = [],
        children: [MockElementNode] = []
    ) {
        self.id = id
        self.role = role
        self.subrole = subrole
        self.title = title
        self.value = value
        self.desc = desc
        self.bounds = bounds
        self.isEnabled = isEnabled
        self.isFocused = isFocused
        self.isSecure = isSecure
        self.actions = actions
        self.children = children
    }

    public func computeTitleHash() -> String? {
        guard let title = title else { return nil }
        var hash: UInt64 = 5381
        for byte in title.utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        return String(format: "%016llx", hash)
    }

    public func toUINode(refId: String, includeBounds: Bool) -> UIElementNode {
        let displayValue: String?
        if isSecure || subrole == "AXSecureTextField" {
            displayValue = "[PROTECTED_SECURE_FIELD]"
        } else {
            displayValue = value
        }

        return UIElementNode(
            refId: refId,
            role: role,
            subrole: subrole,
            title: title,
            value: displayValue,
            desc: desc,
            identifier: id,
            bounds: includeBounds ? bounds : nil,
            isEnabled: isEnabled,
            isFocused: isFocused,
            actions: actions,
            children: []
        )
    }
}

// MARK: - Simulated Window

public final class MockWindow: @unchecked Sendable {
    public let id: String
    public var title: String
    public var bounds: WindowBounds
    public var isFocused: Bool
    public var rootElement: MockElementNode

    public init(
        id: String,
        title: String,
        bounds: WindowBounds,
        isFocused: Bool = false,
        rootElement: MockElementNode
    ) {
        self.id = id
        self.title = title
        self.bounds = bounds
        self.isFocused = isFocused
        self.rootElement = rootElement
    }

    public func toWindowInfo(appName: String, pid: Int32) -> WindowInfo {
        WindowInfo(
            id: id,
            title: title,
            appName: appName,
            pid: pid,
            bounds: bounds,
            isFocused: isFocused,
            isAccessible: true
        )
    }
}

// MARK: - Simulated Application

public final class MockApp: @unchecked Sendable {
    public let pid: Int32
    public var name: String
    public var bundleId: String?
    public var processStartTime: Double
    public var isActive: Bool
    public var isHidden: Bool
    public var windows: [MockWindow]

    public init(
        pid: Int32,
        name: String,
        bundleId: String? = nil,
        processStartTime: Double = 1730000000.0,
        isActive: Bool = true,
        isHidden: Bool = false,
        windows: [MockWindow] = []
    ) {
        self.pid = pid
        self.name = name
        self.bundleId = bundleId
        self.processStartTime = processStartTime
        self.isActive = isActive
        self.isHidden = isHidden
        self.windows = windows
    }

    public func toAppInfo() -> AppInfo {
        AppInfo(
            pid: pid,
            name: name,
            bundleId: bundleId,
            isActive: isActive,
            isHidden: isHidden
        )
    }

    public func toResolvedApp() -> ResolvedApp {
        ResolvedApp(
            pid: pid,
            name: name,
            bundleId: bundleId,
            processStartTime: processStartTime,
            isActive: isActive,
            isHidden: isHidden
        )
    }
}

// MARK: - Default Simulated World

internal enum MockDefaultWorld {
    static func buildApps() -> [MockApp] {
        // 1. MockEditor
        let saveButton = MockElementNode(
            id: "btn_save",
            role: "AXButton",
            title: "Save",
            bounds: WindowBounds(x: 10, y: 10, width: 80, height: 30),
            actions: ["AXPress"]
        )
        let submitButton = MockElementNode(
            id: "btn_submit",
            role: "AXButton",
            title: "Submit",
            bounds: WindowBounds(x: 100, y: 10, width: 80, height: 30),
            actions: ["AXPress"]
        )
        let toolbar = MockElementNode(
            id: "toolbar_main",
            role: "AXToolbar",
            title: "Toolbar",
            bounds: WindowBounds(x: 0, y: 0, width: 1024, height: 50),
            children: [saveButton, submitButton]
        )

        let textArea = MockElementNode(
            id: "text_editor",
            role: "AXTextField",
            title: "Document Area",
            value: "Hello, LaconIQ!",
            bounds: WindowBounds(x: 10, y: 60, width: 1000, height: 500)
        )

        let passwordField = MockElementNode(
            id: "field_password",
            role: "AXTextField",
            subrole: "AXSecureTextField",
            title: "Password",
            value: "super_secret_password",
            bounds: WindowBounds(x: 10, y: 580, width: 300, height: 30),
            isSecure: true
        )

        let editorRoot = MockElementNode(
            id: "editor_window_root",
            role: "AXWindow",
            title: "MockEditor — Untitled.txt",
            bounds: WindowBounds(x: 0, y: 0, width: 1024, height: 768),
            children: [toolbar, textArea, passwordField]
        )

        let editorWindow = MockWindow(
            id: "win_1",
            title: "MockEditor — Untitled.txt",
            bounds: WindowBounds(x: 0, y: 0, width: 1024, height: 768),
            isFocused: true,
            rootElement: editorRoot
        )

        let editorApp = MockApp(
            pid: 1001,
            name: "MockEditor",
            bundleId: "com.laconiq.mock.editor",
            processStartTime: 1730000000.0,
            windows: [editorWindow]
        )

        // 2. MockTerminal
        let promptText = MockElementNode(
            id: "lbl_prompt",
            role: "AXStaticText",
            title: "user@laconiq-mac ~ % ",
            bounds: WindowBounds(x: 110, y: 110, width: 200, height: 20)
        )
        let termInput = MockElementNode(
            id: "term_input",
            role: "AXTextField",
            title: "Command Input",
            value: "",
            bounds: WindowBounds(x: 110, y: 135, width: 680, height: 30),
            actions: ["AXPress"]
        )
        let termGroup = MockElementNode(
            id: "term_group",
            role: "AXGroup",
            title: "TerminalView",
            bounds: WindowBounds(x: 100, y: 100, width: 800, height: 600),
            children: [promptText, termInput]
        )
        let termWindow = MockWindow(
            id: "win-1002-1",
            title: "MockTerminal — zsh",
            bounds: WindowBounds(x: 100, y: 100, width: 800, height: 600),
            rootElement: termGroup
        )
        let termApp = MockApp(
            pid: 1002,
            name: "MockTerminal",
            bundleId: "com.laconiq.mock.terminal",
            processStartTime: 1730000050.0,
            windows: [termWindow]
        )

        // 3. MockSettings
        let usernameField = MockElementNode(
            id: "field_username",
            role: "AXTextField",
            title: "Username",
            value: "admin",
            bounds: WindowBounds(x: 210, y: 220, width: 250, height: 30)
        )
        let settingsRoot = MockElementNode(
            id: "settings_root",
            role: "AXWindow",
            title: "MockSettings — Preferences",
            bounds: WindowBounds(x: 200, y: 200, width: 600, height: 450),
            children: [usernameField]
        )
        let settingsWindow = MockWindow(
            id: "win-1003-1",
            title: "MockSettings — Preferences",
            bounds: WindowBounds(x: 200, y: 200, width: 600, height: 450),
            rootElement: settingsRoot
        )
        let settingsApp = MockApp(
            pid: 1003,
            name: "MockSettings",
            bundleId: "com.laconiq.mock.settings",
            processStartTime: 1730000100.0,
            windows: [settingsWindow]
        )

        return [editorApp, termApp, settingsApp]
    }
}
