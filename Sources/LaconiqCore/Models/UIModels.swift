import Foundation

// MARK: - Application Models

public struct AppInfo: Codable, Equatable, Sendable {
    public let pid: Int32
    public let name: String
    public let bundleId: String?
    public let isActive: Bool
    public let isHidden: Bool

    public init(pid: Int32, name: String, bundleId: String?, isActive: Bool, isHidden: Bool) {
        self.pid = pid
        self.name = name
        self.bundleId = bundleId
        self.isActive = isActive
        self.isHidden = isHidden
    }
}

// MARK: - Window Bounds (Pure Swift Double Coordinates)

public struct WindowBounds: Codable, Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    // MARK: - Pure Swift Geometry Helpers (Zero Apple SDKs)
    public static let zero = WindowBounds(x: 0, y: 0, width: 0, height: 0)

    public var centerX: Double {
        x + width / 2.0
    }

    public var centerY: Double {
        y + height / 2.0
    }

    public var minX: Double { x }
    public var maxX: Double { x + width }
    public var minY: Double { y }
    public var maxY: Double { y + height }

    public var isEmpty: Bool {
        width <= 0 || height <= 0
    }

    public func contains(x px: Double, y py: Double) -> Bool {
        px >= x && px <= (x + width) && py >= y && py <= (y + height)
    }

    public func contains(pointX px: Double, pointY py: Double) -> Bool {
        contains(x: px, y: py)
    }

    public func intersects(_ other: WindowBounds) -> Bool {
        !(other.x >= self.x + self.width ||
          other.x + other.width <= self.x ||
          other.y >= self.y + self.height ||
          other.y + other.height <= self.y)
    }
}

// MARK: - Window Info

public struct WindowInfo: Codable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let appName: String
    public let pid: Int32
    public let bounds: WindowBounds
    public let isFocused: Bool
    public let isAccessible: Bool

    public init(id: String, title: String, appName: String, pid: Int32, bounds: WindowBounds, isFocused: Bool, isAccessible: Bool) {
        self.id = id
        self.title = title
        self.appName = appName
        self.pid = pid
        self.bounds = bounds
        self.isFocused = isFocused
        self.isAccessible = isAccessible
    }
}

// MARK: - UI Element Node

public struct UIElementNode: Codable, Equatable, Sendable {
    public let refId: String
    public let role: String
    public let subrole: String?
    public let title: String?
    public let value: String?
    public let desc: String?
    public let identifier: String?
    public let bounds: WindowBounds?
    public let isEnabled: Bool
    public let isFocused: Bool
    public let actions: [String]
    public var children: [UIElementNode]

    enum CodingKeys: String, CodingKey {
        case refId = "ref_id"
        case role
        case subrole
        case title
        case value
        case desc = "description"
        case identifier
        case bounds
        case isEnabled = "is_enabled"
        case isFocused = "is_focused"
        case actions
        case children
    }

    public init(
        refId: String,
        role: String,
        subrole: String? = nil,
        title: String? = nil,
        value: String? = nil,
        desc: String? = nil,
        identifier: String? = nil,
        bounds: WindowBounds? = nil,
        isEnabled: Bool = true,
        isFocused: Bool = false,
        actions: [String] = [],
        children: [UIElementNode] = []
    ) {
        self.refId = refId
        self.role = role
        self.subrole = subrole
        self.title = title
        self.value = value
        self.desc = desc
        self.identifier = identifier
        self.bounds = bounds
        self.isEnabled = isEnabled
        self.isFocused = isFocused
        self.actions = actions
        self.children = children
    }
}

// MARK: - Snapshot Result

public struct SnapshotResult: Codable, Equatable, Sendable {
    public let snapshotId: String
    public let appName: String
    public let pid: Int32
    public let elementCount: Int
    public let tree: UIElementNode
    public var diff: SnapshotDiffResult?

    enum CodingKeys: String, CodingKey {
        case snapshotId = "snapshot_id"
        case appName = "app"
        case pid
        case elementCount = "element_count"
        case tree
        case diff
    }

    public init(
        snapshotId: String,
        appName: String,
        pid: Int32,
        elementCount: Int,
        tree: UIElementNode,
        diff: SnapshotDiffResult? = nil
    ) {
        self.snapshotId = snapshotId
        self.appName = appName
        self.pid = pid
        self.elementCount = elementCount
        self.tree = tree
        self.diff = diff
    }
}

// MARK: - Snapshot Diff & Verification Models

public struct AttributeChange: Codable, Equatable, Sendable {
    public let from: String?
    public let to: String?

    public init(from: String?, to: String?) {
        self.from = from
        self.to = to
    }
}

public struct ElementMutation: Codable, Equatable, Sendable {
    public let refId: String
    public let role: String
    public let changes: [String: AttributeChange]

    public init(refId: String, role: String, changes: [String: AttributeChange]) {
        self.refId = refId
        self.role = role
        self.changes = changes
    }
}

public struct SnapshotDiffResult: Codable, Equatable, Sendable {
    public let baseSnapshotId: String
    public let targetSnapshotId: String
    public let addedElements: [UIElementNode]
    public let removedRefIds: [String]
    public let modifiedElements: [ElementMutation]
    public let summary: String

    enum CodingKeys: String, CodingKey {
        case baseSnapshotId = "base_snapshot_id"
        case targetSnapshotId = "target_snapshot_id"
        case addedElements = "added_elements"
        case removedRefIds = "removed_ref_ids"
        case modifiedElements = "modified_elements"
        case summary
    }

    public init(
        baseSnapshotId: String,
        targetSnapshotId: String,
        addedElements: [UIElementNode] = [],
        removedRefIds: [String] = [],
        modifiedElements: [ElementMutation] = [],
        summary: String
    ) {
        self.baseSnapshotId = baseSnapshotId
        self.targetSnapshotId = targetSnapshotId
        self.addedElements = addedElements
        self.removedRefIds = removedRefIds
        self.modifiedElements = modifiedElements
        self.summary = summary
    }
}

public struct ElementQueryCriteria: Codable, Equatable, Sendable {
    public var role: String?
    public var titleContains: String?
    public var descContains: String?
    public var valueContains: String?
    public var identifier: String?
    public var isFocused: Bool?
    public var isEnabled: Bool?
    public var maxResults: Int?

    enum CodingKeys: String, CodingKey {
        case role
        case titleContains = "title_contains"
        case descContains = "desc_contains"
        case valueContains = "value_contains"
        case identifier
        case isFocused = "is_focused"
        case isEnabled = "is_enabled"
        case maxResults = "max_results"
    }

    public init(
        role: String? = nil,
        titleContains: String? = nil,
        descContains: String? = nil,
        valueContains: String? = nil,
        identifier: String? = nil,
        isFocused: Bool? = nil,
        isEnabled: Bool? = nil,
        maxResults: Int? = nil
    ) {
        self.role = role
        self.titleContains = titleContains
        self.descContains = descContains
        self.valueContains = valueContains
        self.identifier = identifier
        self.isFocused = isFocused
        self.isEnabled = isEnabled
        self.maxResults = maxResults
    }
}

public struct ElementQueryResult: Codable, Equatable, Sendable {
    public let refId: String
    public let role: String
    public let title: String?
    public let desc: String?
    public let value: String?
    public let bounds: WindowBounds?
    public let matchScore: Double
    public let reason: String

    enum CodingKeys: String, CodingKey {
        case refId = "ref_id"
        case role
        case title
        case desc = "description"
        case value
        case bounds
        case matchScore = "match_score"
        case reason
    }

    public init(
        refId: String,
        role: String,
        title: String?,
        desc: String?,
        value: String?,
        bounds: WindowBounds?,
        matchScore: Double,
        reason: String
    ) {
        self.refId = refId
        self.role = role
        self.title = title
        self.desc = desc
        self.value = value
        self.bounds = bounds
        self.matchScore = matchScore
        self.reason = reason
    }
}

public enum StateVerificationOutcome: String, Codable, Equatable, Sendable {
    case confirmed = "confirmed"
    case notCompleted = "not_completed"
    case outcomeUnknown = "outcome_unknown"
}

public struct StateVerificationResult: Codable, Equatable, Sendable {
    public let outcome: StateVerificationOutcome
    public let targetRefId: String
    public let message: String
    public let verifiedState: [String: String]
    public let durationMs: Double

    enum CodingKeys: String, CodingKey {
        case outcome
        case targetRefId = "target_ref_id"
        case message
        case verifiedState = "verified_state"
        case durationMs = "duration_ms"
    }

    public init(
        outcome: StateVerificationOutcome,
        targetRefId: String,
        message: String,
        verifiedState: [String: String] = [:],
        durationMs: Double = 0.0
    ) {
        self.outcome = outcome
        self.targetRefId = targetRefId
        self.message = message
        self.verifiedState = verifiedState
        self.durationMs = durationMs
    }
}

// MARK: - Generic Command Envelope

public struct CommandEnvelope<T: Codable>: Codable {
    public let ok: Bool
    public let command: String
    public let data: T?
    public let error: String?

    public init(ok: Bool, command: String, data: T? = nil, error: String? = nil) {
        self.ok = ok
        self.command = command
        self.data = data
        self.error = error
    }
}

extension CommandEnvelope: Equatable where T: Equatable {}
extension CommandEnvelope: Sendable where T: Sendable {}

// MARK: - Permission Status

public struct PermissionStatus: Codable, Equatable, Sendable {
    public let accessibility: String
    public let platform: String
    public let osVersion: String
    public let architecture: String

    enum CodingKeys: String, CodingKey {
        case accessibility
        case platform
        case osVersion = "os_version"
        case architecture
    }

    public init(accessibility: String, platform: String, osVersion: String, architecture: String) {
        self.accessibility = accessibility
        self.platform = platform
        self.osVersion = osVersion
        self.architecture = architecture
    }
}
