import Foundation

/// Pure-Swift input validation gate for the `LaconIQ Corridor` approval HUD.
public struct ApprovalHUDGate: Sendable {
    public static let minimumArmingDelaySeconds: Double = 0.600

    public static let keyboardTriggerRejectionReason =
        "Keyboard triggers (Return/Space) are disabled on the approval HUD."

    public static let syntheticSourceRejectionReason =
        "Synthetic non-HID pointer events are rejected by the approval HUD."

    public static let armingDelayRejectionReason =
        "Approval HUD button is still within the 600ms arming delay."

    public init() {}

    public static func shouldAcceptApprovalInput(
        presentedAt: Double,
        eventTimestamp: Double,
        isKeyboardTrigger: Bool,
        isPhysicalHIDSource: Bool
    ) -> (accepted: Bool, rejectionReason: String?) {
        if isKeyboardTrigger {
            return (false, keyboardTriggerRejectionReason)
        }
        if !isPhysicalHIDSource {
            return (false, syntheticSourceRejectionReason)
        }
        guard presentedAt.isFinite,
              eventTimestamp.isFinite,
              (eventTimestamp - presentedAt) >= minimumArmingDelaySeconds else {
            return (false, armingDelayRejectionReason)
        }
        return (true, nil)
    }
}
