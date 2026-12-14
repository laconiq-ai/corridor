import Foundation

// MARK: - Driver Error Definitions

public enum DriverError: Error, Equatable, LocalizedError, Codable, Sendable {
    case unverifiedPlatform(platform: String, details: String)
    case unsupportedOperation(operation: String, reason: String)
    case applicationNotFound(query: AppQuery)
    case ambiguousApplicationName(query: AppQuery, candidates: [AppInfo])
    case windowNotFound(windowId: String)
    case elementNotFound(refId: String)
    case elementNotActionable(refId: String, action: String, reason: String)
    case targetVerificationFailed(reason: String)
    case permissionDenied(reason: String)
    case actionExecutionFailed(action: String, reason: String)
    case invalidKeyCombo(String, reason: String)
    case destructiveShortcutBlocked(combo: String)
    case timeout(operation: String)
    case internalError(message: String)
    case unsupportedInputMode(action: String, reason: String)
    case pilotKeyboardDisabled(action: String, reason: String)
    case sharedInputRequiresHandover(action: String, reason: String)
    case handoverConsentRequired(action: String, app: String, reason: String)
    case handoverInterrupted(action: String, reason: String)
    case userInputActive(action: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case .unverifiedPlatform(let platform, let details):
            return "UNVERIFIED: [\(platform)] \(details)"
        case .unsupportedOperation(let operation, let reason):
            return "UNSUPPORTED: Operation '\(operation)' is unsupported. \(reason)"
        case .applicationNotFound(let query):
            return "APP_NOT_FOUND: Application matching query '\(query)' was not found or is not running."
        case .ambiguousApplicationName(let query, let candidates):
            let candidateList = candidates.map { "\($0.name) (PID: \($0.pid)\($0.bundleId.map { ", bundle: " + $0 } ?? ""))" }.joined(separator: ", ")
            return "AMBIGUOUS_APP_NAME: Ambiguous application query '\(query)'. Multiple candidates found: [\(candidateList)]. Disambiguate using PID or bundle ID."
        case .windowNotFound(let windowId):
            return "WINDOW_NOT_FOUND: Window with id '\(windowId)' was not found."
        case .elementNotFound(let refId):
            return "ELEMENT_NOT_FOUND: Element with reference ID '\(refId)' not found. Next: capture a fresh snapshot, then retry with a new ref."
        case .elementNotActionable(let refId, let action, let reason):
            return "ELEMENT_NOT_ACTIONABLE: Element '\(refId)' cannot perform action '\(action)': \(reason)"
        case .targetVerificationFailed(let reason):
            return "TARGET_VERIFICATION_FAILED: \(reason)"
        case .permissionDenied(let reason):
            return "PERMISSION_DENIED: Accessibility permission denied: \(reason) Next: turn on the launching app in System Settings -> Privacy & Security -> Accessibility, then retry."
        case .actionExecutionFailed(let action, let reason):
            return "ACTION_FAILED: Action '\(action)' failed: \(reason)"
        case .invalidKeyCombo(let combo, let reason):
            return "INVALID_KEY_COMBO: Invalid key combo '\(combo)': \(reason)"
        case .destructiveShortcutBlocked(let combo):
            return "DESTRUCTIVE_SHORTCUT_BLOCKED: Shortcut '\(combo)' stays blocked. Next: choose a shortcut that does not quit, close, or force-quit, then retry."
        case .timeout(let op):
            return "TIMEOUT: Operation '\(op)' timed out."
        case .internalError(let msg):
            return "INTERNAL_ERROR: \(msg)"
        case .unsupportedInputMode(let action, let reason):
            return "UNSUPPORTED_INPUT_MODE: Action '\(action)' cannot be performed using native accessibility. \(reason)"
        case .pilotKeyboardDisabled(let action, let reason):
            return "PILOT_KEYBOARD_DISABLED: Keyboard input for '\(action)' is off on this launch. \(reason) Next: start \(CorridorIdentity.command) mcp, where typing is on, or pass --enable-keyboard. set-value writes the accessibility value without keystrokes."
        case .sharedInputRequiresHandover(let action, let reason):
            return "SHARED_INPUT_REQUIRES_HANDOVER: Action '\(action)' requires foreground focus or shared keyboard input and is blocked in background mode. \(reason) Next: use set-value or click for background-safe work, grant short handover via '\(CorridorIdentity.command) handover --grant --app <App>' with '--interaction-mode handover', or run in an isolated user session/VM with '--interaction-mode isolated --confirm-isolated-session'."
        case .handoverConsentRequired(let action, let app, let reason):
            return "HANDOVER_CONSENT_REQUIRED: Action '\(action)' on '\(app)' requires an active operator handover grant. \(reason) Next: run '\(CorridorIdentity.command) handover --grant --app \(app) --ttl 120' and retry."
        case .handoverInterrupted(let action, let reason):
            return "HANDOVER_INTERRUPTED: Shared-desktop handover for '\(action)' aborted immediately without re-stealing focus: \(reason) Outcome is unknown. Next: inspect the target app, run '\(CorridorIdentity.command) release-takeover' and re-grant handover if needed."
        case .userInputActive(let action, let reason):
            return "USER_INPUT_ACTIVE: Refusing '\(action)' because live human keyboard or pointer activity was detected: \(reason) Next: wait for the operator to finish typing or clicking, then retry."
        }
    }
}

// MARK: - Generic Unverified Platform Driver Base

open class UnverifiedAccessibilityDriver: PlatformAccessibilityDriver, @unchecked Sendable {
    open var allowPhysicalKeyboard: Bool = false
    open var interactionMode: DesktopInteractionMode = .background
    open var handoverConsentStore: HandoverConsentStore? = nil
    public let platformName: String
    public let details: String

    public init(platformName: String, details: String? = nil) {
        self.platformName = platformName
        self.details = details ?? "\(platformName) accessibility adapter is explicitly UNVERIFIED. Next: run \(CorridorIdentity.displayName) on a Mac."
    }

    public func checkPermissions(promptIfNeeded: Bool) -> DriverPermissionStatus {
        DriverPermissionStatus(
            isGranted: false,
            canPrompt: false,
            statusDescription: "UNVERIFIED: \(platformName) accessibility permissions unverified. Next: run \(CorridorIdentity.displayName) on a Mac.",
            platform: platformName
        )
    }

    public func listApplications() throws -> [AppInfo] {
        throw DriverError.unverifiedPlatform(platform: platformName, details: details)
    }

    public func resolveApplication(query: AppQuery) throws -> ResolvedApp {
        throw DriverError.unverifiedPlatform(platform: platformName, details: details)
    }

    public func listWindows() throws -> [WindowInfo] {
        throw DriverError.unverifiedPlatform(platform: platformName, details: details)
    }

    public func captureSnapshot(app: ResolvedApp, options: SnapshotOptions) throws -> (snapshot: SnapshotResult, locators: [ElementLocator]) {
        throw DriverError.unverifiedPlatform(platform: platformName, details: details)
    }

    public func performClick(locator: ElementLocator) throws -> ActionExecutionResult {
        throw DriverError.unverifiedPlatform(platform: platformName, details: details)
    }

    public func performSetValue(locator: ElementLocator, value: String) throws -> ActionExecutionResult {
        throw DriverError.unverifiedPlatform(platform: platformName, details: details)
    }

    public func performFocus(locator: ElementLocator) throws -> ActionExecutionResult {
        throw DriverError.unverifiedPlatform(platform: platformName, details: details)
    }

    public func performType(locator: ElementLocator, text: String, options: TypeOptions) throws -> ActionExecutionResult {
        throw DriverError.unverifiedPlatform(platform: platformName, details: details)
    }

    public func performPress(combo: KeyCombo, targetApp: ResolvedApp, targetWindow: WindowInfo?) throws -> ActionExecutionResult {
        throw DriverError.unverifiedPlatform(platform: platformName, details: details)
    }

    public func verifyElement(locator: ElementLocator) throws -> VerificationOutcome {
        throw DriverError.unverifiedPlatform(platform: platformName, details: details)
    }
}
