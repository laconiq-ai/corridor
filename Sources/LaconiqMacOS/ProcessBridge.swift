#if os(macOS)
import Foundation
import AppKit
import ApplicationServices
import CoreGraphics
import LaconiqCore

public final class ProcessBridge {
    public static let shared = ProcessBridge()

    private init() {}

    /// Checks whether the current process is trusted for macOS Accessibility.
    public func checkAccessibilityPermission(promptIfNeeded: Bool = false) -> Bool {
        if promptIfNeeded {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            return AXIsProcessTrustedWithOptions(options)
        }
        return AXIsProcessTrusted()
    }

    /// Lists running graphical applications.
    public func listApps() -> [AppInfo] {
        return AppResolver.shared.listApplications()
    }

    /// Finds a running application by name (case-insensitive) or PID.
    /// Strictly fails closed on ambiguous matches by throwing or returning single match.
    public func findApp(namedOrPid identifier: String) -> NSRunningApplication? {
        let query = AppQuery.fromString(identifier)
        let apps = NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }
        return try? AppResolver.resolve(query: query, from: apps)
    }

    /// Lists open, visible on-screen windows.
    public func listWindows() -> [WindowInfo] {
        return AppResolver.shared.listWindows()
    }
}
#endif
