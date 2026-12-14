import Foundation

/// Unified abstraction decoupling platform-neutral desktop automation logic
/// from operating system accessibility subsystems.
public protocol PlatformAccessibilityDriver: AnyObject, Sendable {
    /// Whether physical keyboard simulation (press/type) is enabled on this driver.
    var allowPhysicalKeyboard: Bool { get set }

    /// Active desktop interaction mode governing focus, activation, and keyboard arbitration.
    var interactionMode: DesktopInteractionMode { get set }

    /// Shared handover consent store consulted when `interactionMode == .handover`.
    var handoverConsentStore: HandoverConsentStore? { get set }

    /// Active logical session identifier used for handover consent verification.
    var activeSessionId: String { get set }

    /// Checks current accessibility permission status.
    func checkPermissions(promptIfNeeded: Bool) -> DriverPermissionStatus

    /// Lists running graphical applications.
    func listApplications() throws -> [AppInfo]

    /// Resolves an application query to a concrete running application instance.
    func resolveApplication(query: AppQuery) throws -> ResolvedApp

    /// Lists open, visible on-screen windows.
    func listWindows() throws -> [WindowInfo]

    /// Captures the accessibility hierarchy of an application and generates structural locators.
    func captureSnapshot(app: ResolvedApp, options: SnapshotOptions) throws -> (snapshot: SnapshotResult, locators: [ElementLocator])

    /// Performs an accessibility click/press on the resolved element.
    func performClick(locator: ElementLocator) throws -> ActionExecutionResult

    /// Sets the value of an accessibility element (e.g. text field, slider).
    func performSetValue(locator: ElementLocator, value: String) throws -> ActionExecutionResult

    /// Sets explicit accessibility and window focus to an element.
    func performFocus(locator: ElementLocator) throws -> ActionExecutionResult

    /// Types text into an element.
    func performType(locator: ElementLocator, text: String, options: TypeOptions) throws -> ActionExecutionResult

    /// Presses a keyboard shortcut combination bound strictly to a target application and window.
    func performPress(combo: KeyCombo, targetApp: ResolvedApp, targetWindow: WindowInfo?) throws -> ActionExecutionResult

    /// Verifies that a previously captured locator still matches the live element state.
    func verifyElement(locator: ElementLocator) throws -> VerificationOutcome
}

public extension PlatformAccessibilityDriver {
    var interactionMode: DesktopInteractionMode {
        get { allowPhysicalKeyboard ? .isolated : .background }
        set {}
    }

    var handoverConsentStore: HandoverConsentStore? {
        get { nil }
        set {}
    }

    var activeSessionId: String {
        get { "default" }
        set {}
    }
}
