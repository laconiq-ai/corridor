import Foundation

// MARK: - Key Combo & Modifiers

public struct KeyModifier: OptionSet, Codable, Equatable, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let command  = KeyModifier(rawValue: 1 << 0)
    public static let shift    = KeyModifier(rawValue: 1 << 1)
    public static let option   = KeyModifier(rawValue: 1 << 2) // alt
    public static let control  = KeyModifier(rawValue: 1 << 3)
    public static let function = KeyModifier(rawValue: 1 << 4)

    public static func parse(_ string: String) -> KeyModifier? {
        switch string.lowercased().trimmingCharacters(in: .whitespaces) {
        case "cmd", "command", "super", "win", "meta": return .command
        case "shift": return .shift
        case "opt", "option", "alt": return .option
        case "ctrl", "control": return .control
        case "fn", "function": return .function
        default: return nil
        }
    }
}

public struct KeyCombo: Codable, Equatable, Sendable, Hashable {
    public let rawString: String
    public let modifiers: KeyModifier
    public let key: String

    public init(modifiers: KeyModifier, key: String, rawString: String? = nil) {
        self.modifiers = modifiers
        self.key = key.lowercased().trimmingCharacters(in: .whitespaces)
        self.rawString = rawString ?? Self.format(modifiers: modifiers, key: self.key)
    }

    public init(key: String, modifiers: KeyModifier = []) {
        self.modifiers = modifiers
        self.key = key.lowercased().trimmingCharacters(in: .whitespaces)
        self.rawString = Self.format(modifiers: modifiers, key: self.key)
    }

    public init(key: String, modifiers: [String]) {
        var mods: KeyModifier = []
        for m in modifiers {
            if let parsed = KeyModifier.parse(m) {
                mods.insert(parsed)
            }
        }
        self.modifiers = mods
        self.key = key.lowercased().trimmingCharacters(in: .whitespaces)
        self.rawString = Self.format(modifiers: mods, key: self.key)
    }

    public static func parse(_ combo: String) throws -> KeyCombo {
        let trimmed = combo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw DriverError.invalidKeyCombo(combo, reason: "Key combo cannot be empty.")
        }

        // Check for trailing literal plus key (e.g. "cmd++", "ctrl+shift++")
        if trimmed.hasSuffix("+") {
            let withoutLastPlus = trimmed.dropLast().trimmingCharacters(in: .whitespaces)
            if withoutLastPlus.hasSuffix("+") {
                let modifierString = withoutLastPlus.dropLast().trimmingCharacters(in: .whitespaces)
                if modifierString.hasSuffix("+") || modifierString.isEmpty {
                    throw DriverError.invalidKeyCombo(combo, reason: "Malformed key combo: repeated '+' delimiter or missing modifier.")
                }
                if modifierString.hasPrefix("+") {
                    throw DriverError.invalidKeyCombo(combo, reason: "Malformed key combo: leading '+' delimiter.")
                }
                let rawModParts = modifierString.split(separator: "+", omittingEmptySubsequences: false)
                if rawModParts.contains(where: { $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                    throw DriverError.invalidKeyCombo(combo, reason: "Malformed key combo: empty token or repeated '+' delimiter.")
                }
                var modifiers: KeyModifier = []
                for part in rawModParts {
                    let modName = String(part).trimmingCharacters(in: .whitespaces)
                    guard let mod = KeyModifier.parse(modName) else {
                        throw DriverError.invalidKeyCombo(combo, reason: "Invalid modifier in combo: '\(modName)'")
                    }
                    modifiers.insert(mod)
                }
                return KeyCombo(modifiers: modifiers, key: "+", rawString: trimmed)
            } else {
                throw DriverError.invalidKeyCombo(combo, reason: "Malformed key combo: trailing '+' delimiter.")
            }
        }

        if trimmed.hasPrefix("+") {
            throw DriverError.invalidKeyCombo(combo, reason: "Malformed key combo: leading '+' delimiter.")
        }

        let rawParts = trimmed.split(separator: "+", omittingEmptySubsequences: false)
        if rawParts.contains(where: { $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
            throw DriverError.invalidKeyCombo(combo, reason: "Malformed key combo: empty token or repeated '+' delimiter.")
        }

        let parts = rawParts.map { String($0).trimmingCharacters(in: .whitespaces) }
        guard !parts.isEmpty else {
            throw DriverError.invalidKeyCombo(combo, reason: "Invalid format.")
        }

        var modifiers: KeyModifier = []
        var keyPart: String? = nil

        for part in parts {
            if let mod = KeyModifier.parse(part) {
                modifiers.insert(mod)
            } else {
                if keyPart != nil {
                    throw DriverError.invalidKeyCombo(combo, reason: "Multiple target keys specified in combo: '\(keyPart!)' and '\(part)'")
                }
                keyPart = part.lowercased()
            }
        }

        guard let key = keyPart, !key.isEmpty else {
            throw DriverError.invalidKeyCombo(combo, reason: "No target key specified in combo '\(combo)'")
        }

        return KeyCombo(modifiers: modifiers, key: key, rawString: trimmed)
    }

    public var isDestructive: Bool {
        let k = key.lowercased()
        if modifiers.contains(.command) && (k == "q" || k == "w") {
            return true
        }
        if modifiers.contains(.command) && modifiers.contains(.option) && (k == "esc" || k == "escape") {
            return true
        }
        if modifiers.contains(.control) && modifiers.contains(.command) && k == "q" {
            return true
        }
        if modifiers.contains(.control) && modifiers.contains(.option) && (k == "delete" || k == "backspace") {
            return true
        }
        return false
    }

    private static func format(modifiers: KeyModifier, key: String) -> String {
        var parts: [String] = []
        if modifiers.contains(.control) { parts.append("ctrl") }
        if modifiers.contains(.option) { parts.append("opt") }
        if modifiers.contains(.shift) { parts.append("shift") }
        if modifiers.contains(.command) { parts.append("cmd") }
        if modifiers.contains(.function) { parts.append("fn") }
        parts.append(key)
        return parts.joined(separator: "+")
    }
}

// MARK: - Snapshot Options

public struct SnapshotOptions: Codable, Equatable, Sendable {
    public let skeleton: Bool
    public let maxDepth: Int
    public let maxElementCount: Int
    public let maxStringLength: Int
    public let includeBounds: Bool
    public let targetWindowId: String?

    /// Highest depth the accessibility reader walks. Schema and reader share this cap.
    public static let maxDepthCap = 50

    /// Highest element count the accessibility reader walks. Schema and reader share this cap.
    public static let maxElementsCap = 1000

    public var skeletonOnly: Bool { skeleton }
    public var maxElements: Int { maxElementCount }

    public static let `default` = SnapshotOptions()

    public init(
        skeleton: Bool = false,
        maxDepth: Int = 12,
        maxElementCount: Int = 1000,
        maxStringLength: Int = 256,
        includeBounds: Bool = true,
        targetWindowId: String? = nil
    ) {
        self.skeleton = skeleton
        self.maxDepth = min(max(maxDepth, 1), Self.maxDepthCap)
        self.maxElementCount = min(max(maxElementCount, 1), Self.maxElementsCap)
        self.maxStringLength = max(maxStringLength, 1)
        self.includeBounds = includeBounds
        self.targetWindowId = targetWindowId
    }

    public init(
        maxDepth: Int = 12,
        maxElements: Int,
        includeBounds: Bool = true,
        skeletonOnly: Bool = false,
        maxStringLength: Int = 256,
        targetWindowId: String? = nil
    ) {
        self.init(
            skeleton: skeletonOnly,
            maxDepth: maxDepth,
            maxElementCount: maxElements,
            maxStringLength: maxStringLength,
            includeBounds: includeBounds,
            targetWindowId: targetWindowId
        )
    }
}

// MARK: - App Query & Resolved App

public struct AppQuery: Codable, Equatable, Sendable, Hashable {
    public let name: String?
    public let pid: Int32?
    public let bundleId: String?

    public init(name: String? = nil, pid: Int32? = nil, bundleId: String? = nil) {
        self.name = name
        self.pid = pid
        self.bundleId = bundleId
    }

    public static func name(_ name: String) -> AppQuery {
        AppQuery(name: name)
    }

    public static func pid(_ pid: Int32) -> AppQuery {
        AppQuery(pid: pid)
    }

    public static func bundleId(_ bundleId: String) -> AppQuery {
        AppQuery(bundleId: bundleId)
    }

    public static func fromString(_ query: String) -> AppQuery {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if let numericPid = Int32(trimmed) {
            return AppQuery(pid: numericPid)
        }
        if trimmed.contains(".") && !trimmed.contains(" ") {
            return AppQuery(bundleId: trimmed)
        }
        return AppQuery(name: trimmed)
    }
}

extension AppQuery: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) {
        self = AppQuery.fromString(value)
    }
}

public struct ResolvedApp: Codable, Equatable, Sendable {
    public let pid: Int32
    public let name: String
    public let bundleId: String?
    public let processStartTime: Double
    public let isActive: Bool
    public let isHidden: Bool

    public init(
        pid: Int32,
        name: String,
        bundleId: String? = nil,
        processStartTime: Double = 0.0,
        isActive: Bool = true,
        isHidden: Bool = false
    ) {
        self.pid = pid
        self.name = name
        self.bundleId = bundleId
        self.processStartTime = processStartTime
        self.isActive = isActive
        self.isHidden = isHidden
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
}

// MARK: - Type Options

public struct TypeOptions: Codable, Equatable, Sendable {
    public let clearExisting: Bool
    public let typingIntervalMs: Double
    public let pressReturnAfter: Bool

    public static let `default` = TypeOptions()

    public init(
        clearExisting: Bool = false,
        typingIntervalMs: Double = 15.0,
        pressReturnAfter: Bool = false
    ) {
        self.clearExisting = clearExisting
        self.typingIntervalMs = typingIntervalMs
        self.pressReturnAfter = pressReturnAfter
    }
}
