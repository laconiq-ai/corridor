#if os(macOS)
import Foundation
import ApplicationServices
import AppKit
import LaconiqCore

public final class AccessibilityBridge {
    public static let shared = AccessibilityBridge()

    private init() {}

    // MARK: - Attribute Readers

    public func getAttribute<T>(_ element: AXUIElement, _ attribute: String) -> T? {
        return AXElementReader.shared.copyAttribute(element, attribute)
    }

    public func getPosition(_ element: AXUIElement) -> CGPoint? {
        return AXElementReader.shared.getPosition(element)
    }

    public func getSize(_ element: AXUIElement) -> CGSize? {
        return AXElementReader.shared.getSize(element)
    }

    public func getActions(_ element: AXUIElement) -> [String] {
        return AXElementReader.shared.copyActionNames(element)
    }

    // MARK: - Tree Traversal & Snapshotting

    public func captureSnapshot(
        app: NSRunningApplication,
        maxDepth: Int = 12,
        skeleton: Bool = false
    ) -> SnapshotResult? {
        let startTime = AppResolver.shared.getProcessStartTime(pid: app.processIdentifier)
        let resolvedApp = ResolvedApp(
            pid: app.processIdentifier,
            name: app.localizedName ?? "Unknown",
            bundleId: app.bundleIdentifier,
            processStartTime: startTime > 0 ? startTime : (app.launchDate?.timeIntervalSince1970 ?? 0.0),
            isActive: app.isActive,
            isHidden: app.isHidden
        )

        let options = SnapshotOptions(
            skeleton: skeleton,
            maxDepth: maxDepth,
            includeBounds: true
        )

        let snapshotId = "s" + UUID().uuidString.prefix(8).lowercased()
        do {
            let (snapshot, _, elementMap) = try AXElementReader.shared.captureSnapshot(
                app: resolvedApp,
                options: options,
                snapshotId: snapshotId
            )
            RefRegistry.shared.registerSnapshot(id: snapshotId, elements: elementMap)
            return snapshot
        } catch {
            return nil
        }
    }
}
#endif
