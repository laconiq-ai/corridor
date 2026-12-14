import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// MARK: - Broker Reason Codes & Errors

public enum BrokerError: Error, LocalizedError, Equatable, Sendable, Codable {
    case brokerUnavailable(reason: String)
    case brokerUnattributable(fields: [String], detail: String)

    public var reasonCode: String {
        switch self {
        case .brokerUnavailable:
            return "mcp_broker_unavailable"
        case .brokerUnattributable:
            return "mcp_broker_unattributable"
        }
    }

    public var errorDescription: String? {
        let next = "Next: fix the file named by \(BrokerContext.contextEnvironmentVariable) so this user owns it and its mode is 0600, or unset \(BrokerContext.contextEnvironmentVariable). \(CorridorIdentity.displayName) starts without a broker file. An invalid file stops startup."
        switch self {
        case .brokerUnavailable(let reason):
            return "[\(reasonCode)] Broker unavailable: \(reason). \(next)"
        case .brokerUnattributable(let fields, let detail):
            return "[\(reasonCode)] Broker unattributable on fields [\(fields.joined(separator: ", "))]: \(detail). \(next)"
        }
    }
}

// MARK: - Dynamic Coding Key for flexible encoding

private struct DynamicCodingKey: CodingKey {
    var stringValue: String
    var intValue: Int?

    init?(stringValue: String) {
        self.stringValue = stringValue
        self.intValue = nil
    }

    init?(intValue: Int) {
        self.stringValue = String(intValue)
        self.intValue = intValue
    }

    init(key: String) {
        self.stringValue = key
        self.intValue = nil
    }
}

// MARK: - Effective Policy & Invisibility Filter

public struct EffectivePolicy: Codable, Equatable, Sendable, MCPToolFilter {
    public let killSwitchEngaged: Bool
    public let perTurnCallBudget: Int
    public let allowlist: [String]
    public let tools: [String: [String: AnyCodable]]

    public var allowedTools: Set<String> {
        Set(allowlist)
    }

    public init(
        killSwitchEngaged: Bool = false,
        perTurnCallBudget: Int = 32,
        allowlist: [String] = [],
        tools: [String: [String: AnyCodable]] = [:]
    ) {
        self.killSwitchEngaged = killSwitchEngaged
        self.perTurnCallBudget = max(1, perTurnCallBudget)
        self.allowlist = allowlist
        self.tools = tools
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let dict = try? container.decode([String: AnyCodable].self) {
            func extractBool(_ val: Any?) -> Bool? {
                if let b = val as? Bool { return b }
                if let num = val as? NSNumber { return num.boolValue }
                if let str = val as? String { return Bool(str) }
                return nil
            }

            func extractInt(_ val: Any?) -> Int? {
                if let i = val as? Int { return i }
                if let i64 = val as? Int64 { return Int(i64) }
                if let num = val as? NSNumber { return num.intValue }
                if let str = val as? String { return Int(str) }
                return nil
            }

            let killSwitch = extractBool(dict["kill_switch_engaged"]?.value)
                ?? extractBool(dict["killSwitchEngaged"]?.value)
                ?? false
            let budget = extractInt(dict["per_turn_call_budget"]?.value)
                ?? extractInt(dict["perTurnCallBudget"]?.value)
                ?? 32

            var list: [String] = []
            if let arr = dict["allowlist"]?.value as? [String] {
                list = arr
            } else if let arrCodable = dict["allowlist"]?.value as? [AnyCodable] {
                list = arrCodable.compactMap { $0.value as? String }
            } else if let arrAllowed = dict["allowed_tools"]?.value as? [String] {
                list = arrAllowed
            } else if let arrAllowedCodable = dict["allowedTools"]?.value as? [String] {
                list = arrAllowedCodable
            }

            var toolMap: [String: [String: AnyCodable]] = [:]
            if let nestedTools = dict["tools"]?.value as? [String: [String: Any]] {
                for (k, v) in nestedTools {
                    toolMap[k] = v.mapValues(AnyCodable.init)
                }
            } else if let directTools = try? container.decode([String: [String: AnyCodable]].self) {
                toolMap = directTools
            }

            self.killSwitchEngaged = killSwitch
            self.perTurnCallBudget = max(1, budget)
            self.allowlist = list.isEmpty ? Array(toolMap.keys) : list
            self.tools = toolMap
        } else if let directDict = try? container.decode([String: [String: AnyCodable]].self) {
            self.killSwitchEngaged = false
            self.perTurnCallBudget = 32
            self.allowlist = Array(directDict.keys)
            self.tools = directDict
        } else {
            self.killSwitchEngaged = false
            self.perTurnCallBudget = 32
            self.allowlist = []
            self.tools = [:]
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: DynamicCodingKey.self)
        try container.encode(killSwitchEngaged, forKey: DynamicCodingKey(key: "kill_switch_engaged"))
        try container.encode(perTurnCallBudget, forKey: DynamicCodingKey(key: "per_turn_call_budget"))
        try container.encode(allowlist, forKey: DynamicCodingKey(key: "allowlist"))
        try container.encode(tools, forKey: DynamicCodingKey(key: "tools"))
    }

    public func isToolAllowed(_ toolName: String) -> Bool {
        if killSwitchEngaged { return false }
        if allowlist.contains(toolName) || tools[toolName] != nil { return true }
        let canonical = toolName.hasPrefix("desktop_") ? toolName : "desktop_\(toolName)"
        let stripped = toolName.hasPrefix("desktop_") ? String(toolName.dropFirst("desktop_".count)) : toolName
        let dashed = stripped.replacingOccurrences(of: "_", with: "-")
        return allowlist.contains(canonical)
            || allowlist.contains(stripped)
            || allowlist.contains(dashed)
            || tools[canonical] != nil
            || tools[stripped] != nil
    }

    public subscript(key: String) -> [String: AnyCodable]? {
        tools[key]
    }
}

// MARK: - Broker Context

public struct BrokerContext: Codable, Equatable, Sendable {
    public static let contextEnvironmentVariable = "LACONIQ_MCP_BROKER_CONTEXT"
    public static let defaultVersion = 1

    public let tenantId: String
    public let spaceId: String
    public let conversationId: String
    public let turnId: String
    public let runId: String
    public let agentId: String
    public let correlationId: String
    public let fencingToken: String
    public let effectivePolicy: EffectivePolicy

    public let capabilityId: String?
    public let runnerId: String?
    public let databaseUrl: String?
    public let version: Int

    public var perTurnCallBudget: Int {
        effectivePolicy.perTurnCallBudget
    }

    public var fencingTokenInt: Int64? {
        Int64(fencingToken)
    }

    public var brokerId: String {
        let material = "\(spaceId)|\(conversationId)|\(turnId)|\(runId)|\(correlationId)|\(fencingToken)"
        let fullDigest = DigestEngine.sha256(material)
        return String(fullDigest.prefix(32))
    }

    public var admission: [String: AnyCodable] {
        var dict: [String: AnyCodable] = [
            "tenant_id": AnyCodable(tenantId),
            "space_id": AnyCodable(spaceId),
            "conversation_id": AnyCodable(conversationId),
            "turn_id": AnyCodable(turnId),
            "run_id": AnyCodable(runId),
            "agent_id": AnyCodable(agentId),
            "correlation_id": AnyCodable(correlationId),
            "fencing_token": AnyCodable(fencingToken)
        ]
        if let cap = capabilityId { dict["capability_id"] = AnyCodable(cap) }
        if let runner = runnerId { dict["runner_id"] = AnyCodable(runner) }
        return dict
    }

    // MARK: - Initializer

    public init(
        tenantId: String,
        spaceId: String,
        conversationId: String,
        turnId: String,
        runId: String,
        agentId: String,
        correlationId: String,
        fencingToken: String,
        effectivePolicy: EffectivePolicy,
        capabilityId: String? = nil,
        runnerId: String? = nil,
        databaseUrl: String? = nil,
        version: Int = defaultVersion
    ) throws {
        self.tenantId = tenantId
        self.spaceId = spaceId
        self.conversationId = conversationId
        self.turnId = turnId
        self.runId = runId
        self.agentId = agentId
        self.correlationId = correlationId
        self.fencingToken = fencingToken
        self.effectivePolicy = effectivePolicy
        self.capabilityId = capabilityId
        self.runnerId = runnerId
        self.databaseUrl = databaseUrl
        self.version = version

        try Self.validateAttributable(
            conversationId: conversationId,
            turnId: turnId,
            runId: runId,
            correlationId: correlationId,
            capabilityId: capabilityId
        )
    }

    // MARK: - Validation Helpers

    public static func isValidCanonicalUUID(_ string: String) -> Bool {
        guard string.count == 36 else { return false }
        let chars = Array(string.utf8)
        if chars[8] != 0x2D || chars[13] != 0x2D || chars[18] != 0x2D || chars[23] != 0x2D {
            return false
        }
        for (index, c) in chars.enumerated() {
            if index == 8 || index == 13 || index == 18 || index == 23 { continue }
            let isHex = (c >= 0x30 && c <= 0x39) ||
                        (c >= 0x61 && c <= 0x66) ||
                        (c >= 0x41 && c <= 0x46)
            if !isHex { return false }
        }
        return true
    }

    public static func validateAttributable(
        conversationId: String,
        turnId: String,
        runId: String,
        correlationId: String,
        capabilityId: String?
    ) throws {
        var badFields: [String] = []
        if !isValidCanonicalUUID(conversationId) { badFields.append("conversation_id") }
        if !isValidCanonicalUUID(turnId) { badFields.append("turn_id") }
        if !isValidCanonicalUUID(runId) { badFields.append("run_id") }
        if !isValidCanonicalUUID(correlationId) { badFields.append("correlation_id") }
        if let cap = capabilityId, !isValidCanonicalUUID(cap) { badFields.append("capability_id") }

        if !badFields.isEmpty {
            let hint = "the broker context holds the conversation/evidence uuid form; the dispatch/runner form is text shaped run_<32 hex> and is what the board shows in current_dispatch.run_id"
            throw BrokerError.brokerUnattributable(
                fields: badFields,
                detail: "Canonical UUID check failed for \(badFields.joined(separator: ", ")) — \(hint)"
            )
        }
    }

    // MARK: - Loading & POSIX File Security Enforcement

    public static func loadFromEnvironment(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        expectedUid: uid_t = getuid()
    ) throws -> BrokerContext {
        guard let path = environment[contextEnvironmentVariable]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !path.isEmpty else {
            throw BrokerError.brokerUnavailable(reason: "\(contextEnvironmentVariable) environment variable is not set or empty")
        }
        return try loadFromFile(atPath: path, expectedUid: expectedUid)
    }

    public static func loadFromFile(
        atPath path: String,
        expectedUid: uid_t = getuid()
    ) throws -> BrokerContext {
        let cleanPath = (path as NSString).standardizingPath

        // 1. lstat verification
        var statBuf = stat()
        guard lstat(cleanPath, &statBuf) == 0 else {
            throw BrokerError.brokerUnavailable(reason: "Context file not found or inaccessible at '\(cleanPath)' (errno: \(errno))")
        }

        // 2. Symlink check
        if (statBuf.st_mode & S_IFMT) == S_IFLNK {
            throw BrokerError.brokerUnavailable(reason: "Context file is a symbolic link: '\(cleanPath)'")
        }

        // 3. Regular file check
        guard (statBuf.st_mode & S_IFMT) == S_IFREG else {
            throw BrokerError.brokerUnavailable(reason: "Context path is not a regular file: '\(cleanPath)'")
        }

        // 4. Ownership verification
        guard statBuf.st_uid == expectedUid else {
            throw BrokerError.brokerUnavailable(reason: "Context file ownership mismatch: expected UID \(expectedUid), got \(statBuf.st_uid)")
        }

        // 5. Strict 0600 permissions verification (S_IRUSR | S_IWUSR)
        let currentMode = UInt16(statBuf.st_mode & 0o777)
        guard currentMode == 0o600 else {
            throw BrokerError.brokerUnavailable(reason: String(format: "Insecure context file permissions: 0o%04o (strictly requires 0o0600 / S_IRUSR | S_IWUSR)", currentMode))
        }

        // 6. Safe open with O_NOFOLLOW + fstat defense against TOCTOU races
        let fd = open(cleanPath, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else {
            throw BrokerError.brokerUnavailable(reason: "Failed to open context file descriptor (errno: \(errno))")
        }
        defer { close(fd) }

        var fdStat = stat()
        guard fstat(fd, &fdStat) == 0 else {
            throw BrokerError.brokerUnavailable(reason: "Failed to fstat context file descriptor (errno: \(errno))")
        }
        guard (fdStat.st_mode & S_IFMT) == S_IFREG,
              fdStat.st_uid == expectedUid,
              UInt16(fdStat.st_mode & 0o777) == 0o600 else {
            throw BrokerError.brokerUnavailable(reason: "Descriptor security verification failed on opened context file")
        }

        // 7. Hermetic data read
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let bytesRead = read(fd, &buffer, buffer.count)
            if bytesRead < 0 {
                throw BrokerError.brokerUnavailable(reason: "I/O error reading context file (errno: \(errno))")
            }
            if bytesRead == 0 { break }
            data.append(buffer, count: bytesRead)
        }

        guard !data.isEmpty else {
            throw BrokerError.brokerUnavailable(reason: "Context file is empty at '\(cleanPath)'")
        }

        return try parse(data: data)
    }

    public static func parse(data: Data) throws -> BrokerContext {
        guard let jsonObject = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw BrokerError.brokerUnavailable(reason: "Context file does not contain a valid JSON object")
        }

        // Field extraction supporting both camelCase and snake_case
        func getString(_ camel: String, _ snake: String) -> String? {
            (jsonObject[camel] as? String) ?? (jsonObject[snake] as? String)
        }

        guard let tenant = getString("tenantId", "tenant_id"), !tenant.isEmpty,
              let space = getString("spaceId", "space_id"), !space.isEmpty,
              let conv = getString("conversationId", "conversation_id"), !conv.isEmpty,
              let turn = getString("turnId", "turn_id"), !turn.isEmpty,
              let run = getString("runId", "run_id"), !run.isEmpty,
              let agent = getString("agentId", "agent_id"), !agent.isEmpty,
              let corr = getString("correlationId", "correlation_id"), !corr.isEmpty else {
            throw BrokerError.brokerUnavailable(reason: "Context JSON missing required identity fields (tenant_id, space_id, conversation_id, turn_id, run_id, agent_id, correlation_id)")
        }

        // Fencing token (handles Int or String)
        let fencingToken: String
        if let tokenStr = (jsonObject["fencingToken"] as? String) ?? (jsonObject["fencing_token"] as? String) {
            fencingToken = tokenStr
        } else if let tokenNum = (jsonObject["fencingToken"] as? NSNumber) ?? (jsonObject["fencing_token"] as? NSNumber) {
            fencingToken = tokenNum.stringValue
        } else {
            throw BrokerError.brokerUnavailable(reason: "Context JSON missing required fencing_token")
        }

        // Parse policy
        let policyRaw = jsonObject["effectivePolicy"] ?? jsonObject["effective_policy"]
        let effectivePolicy: EffectivePolicy
        if let policyDict = policyRaw as? [String: Any] {
            let policyData = try JSONSerialization.data(withJSONObject: policyDict)
            effectivePolicy = try JSONDecoder().decode(EffectivePolicy.self, from: policyData)
        } else {
            effectivePolicy = EffectivePolicy()
        }

        let capId = getString("capabilityId", "capability_id")
        let runner = getString("runnerId", "runner_id")
        let dbUrl = getString("databaseUrl", "database_url")
        let ver = (jsonObject["version"] as? Int) ?? defaultVersion

        return try BrokerContext(
            tenantId: tenant,
            spaceId: space,
            conversationId: conv,
            turnId: turn,
            runId: run,
            agentId: agent,
            correlationId: corr,
            fencingToken: fencingToken,
            effectivePolicy: effectivePolicy,
            capabilityId: capId,
            runnerId: runner,
            databaseUrl: dbUrl,
            version: ver
        )
    }

    // MARK: - Atomic Context Writer (for tests and parent orchestrators)

    public static func writeContextFile(to path: String, context: BrokerContext) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        let data = try encoder.encode(context)

        let dir = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [
            .posixPermissions: 0o700
        ])

        let tempPath = "\(path).tmp.\(UUID().uuidString)"
        let fd = open(tempPath, O_WRONLY | O_CREAT | O_EXCL, S_IRUSR | S_IWUSR)
        guard fd >= 0 else {
            throw BrokerError.brokerUnavailable(reason: "Failed to create temp context file at '\(tempPath)' (errno: \(errno))")
        }
        fchmod(fd, 0o600)

        let written = data.withUnsafeBytes { raw in
            write(fd, raw.baseAddress, data.count)
        }
        guard written == data.count else {
            close(fd)
            unlink(tempPath)
            throw BrokerError.brokerUnavailable(reason: "Incomplete context file write (errno: \(errno))")
        }
        fsync(fd)
        close(fd)

        guard rename(tempPath, path) == 0 else {
            unlink(tempPath)
            throw BrokerError.brokerUnavailable(reason: "Failed to rename temp context file (errno: \(errno))")
        }
        chmod(path, 0o600)
    }
}
