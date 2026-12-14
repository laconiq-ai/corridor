#if os(macOS)
import Foundation
import ApplicationServices
import LaconiqCore

/// Thread-safe registry holding live AXUIElement references mapped to snapshot @ref identifiers.
public final class RefRegistry {
    public static let shared = RefRegistry()

    private let lock = NSLock()
    private var activeSnapshotId: String?
    private var elementMap: [String: AXUIElement] = [:]

    private init() {}

    /// Registers a new snapshot and stores elements.
    public func registerSnapshot(id: String, elements: [String: AXUIElement]) {
        lock.lock()
        defer { lock.unlock() }
        self.activeSnapshotId = id
        self.elementMap = elements
    }

    /// Registers a verified live element for atomic operation dispatch.
    public func registerLiveElement(refId: String, element: AXUIElement) {
        lock.lock()
        defer { lock.unlock() }
        self.elementMap[refId] = element
    }

    /// Resolves an element by its ref identifier (e.g., "@s123:e4" or "e4").
    public func resolve(refId: String) -> AXUIElement? {
        lock.lock()
        defer { lock.unlock() }

        // Direct lookup
        if let element = elementMap[refId] {
            return element
        }

        // Try normalizing if the caller passed "e4" instead of full "@s...:e4"
        if !refId.contains(":") && !refId.hasPrefix("@"), let snapId = activeSnapshotId {
            let normalized = "@\(snapId):\(refId)"
            if let element = elementMap[normalized] {
                return element
            }
        }

        return nil
    }

    /// Gets current snapshot ID
    public var currentSnapshotId: String? {
        lock.lock()
        defer { lock.unlock() }
        return activeSnapshotId
    }

    /// Clears the registry
    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        activeSnapshotId = nil
        elementMap.removeAll()
    }
}
#endif
