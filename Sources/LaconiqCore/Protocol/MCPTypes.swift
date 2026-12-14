import Foundation

// MARK: - JSON-RPC Request ID

public enum JSONRPCId: Codable, Equatable, Hashable, Sendable {
    case string(String)
    case number(Int64)
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let intVal = try? container.decode(Int64.self) {
            self = .number(intVal)
        } else if let strVal = try? container.decode(String.self) {
            self = .string(strVal)
        } else {
            self = .null
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let str): try container.encode(str)
        case .number(let num): try container.encode(num)
        case .null: try container.encodeNil()
        }
    }

    public var rawValue: Any {
        switch self {
        case .string(let s): return s
        case .number(let n): return n
        case .null: return NSNull()
        }
    }
}

// MARK: - JSON-RPC Protocol Messages

public struct JSONRPCRequest: Codable, Sendable {
    public let jsonrpc: String
    public let id: JSONRPCId?
    public let method: String
    public let params: [String: AnyCodable]?

    public init(jsonrpc: String = "2.0", id: JSONRPCId? = nil, method: String, params: [String: AnyCodable]? = nil) {
        self.jsonrpc = jsonrpc
        self.id = id
        self.method = method
        self.params = params
    }
}

public struct JSONRPCResponse: Codable, Sendable {
    public let jsonrpc: String
    public let id: JSONRPCId?
    public let result: AnyCodable?
    public let error: JSONRPCError?

    public init(id: JSONRPCId?, result: AnyCodable) {
        self.jsonrpc = "2.0"
        self.id = id
        self.result = result
        self.error = nil
    }

    public init(id: JSONRPCId?, error: JSONRPCError) {
        self.jsonrpc = "2.0"
        self.id = id
        self.result = nil
        self.error = error
    }
}

public struct JSONRPCError: Codable, Sendable, Equatable {
    public let code: Int
    public let message: String
    public let data: AnyCodable?

    public init(code: Int, message: String, data: AnyCodable? = nil) {
        self.code = code
        self.message = message
        self.data = data
    }

    public static let parseError = JSONRPCError(code: -32700, message: "Parse error: Invalid JSON")
    public static let invalidRequest = JSONRPCError(code: -32600, message: "Invalid Request: Malformed JSON-RPC 2.0 envelope")
    public static func methodNotFound(_ method: String) -> JSONRPCError {
        JSONRPCError(code: -32601, message: "Method not found: '\(method)'")
    }
    public static func invalidParams(_ detail: String) -> JSONRPCError {
        JSONRPCError(code: -32602, message: "Invalid params: \(detail)")
    }
    public static func internalError(_ detail: String) -> JSONRPCError {
        JSONRPCError(code: -32603, message: "Internal error: \(detail)")
    }
    public static let serverNotInitialized = JSONRPCError(code: -32002, message: "Server not initialized: 'initialize' must precede tool requests")
}

// MARK: - MCP Tool Schema Types

public struct MCPToolAnnotations: Codable, Sendable, Equatable {
    public let title: String
    public let readOnlyHint: Bool?
    public let destructiveHint: Bool?
    public let idempotentHint: Bool?
    public let openWorldHint: Bool?

    public init(
        title: String,
        readOnlyHint: Bool? = nil,
        destructiveHint: Bool? = nil,
        idempotentHint: Bool? = nil,
        openWorldHint: Bool? = nil
    ) {
        self.title = title
        self.readOnlyHint = readOnlyHint
        self.destructiveHint = destructiveHint
        self.idempotentHint = idempotentHint
        self.openWorldHint = openWorldHint
    }
}

public struct MCPTool: Codable, Sendable, Equatable {
    public let name: String
    public let title: String
    public let description: String
    public let inputSchema: MCPToolInputSchema
    public let annotations: MCPToolAnnotations
    public let readOnlyHint: Bool?
    public let destructiveHint: Bool?
    public let idempotentHint: Bool?
    public let openWorldHint: Bool?

    public init(
        name: String,
        title: String? = nil,
        description: String,
        inputSchema: MCPToolInputSchema,
        readOnlyHint: Bool? = nil,
        destructiveHint: Bool? = nil,
        idempotentHint: Bool? = nil,
        openWorldHint: Bool? = nil
    ) {
        let resolvedTitle = title ?? Self.humanizeToolName(name)
        self.name = name
        self.title = resolvedTitle
        self.description = description
        self.inputSchema = inputSchema
        self.annotations = MCPToolAnnotations(
            title: resolvedTitle,
            readOnlyHint: readOnlyHint,
            destructiveHint: destructiveHint,
            idempotentHint: idempotentHint,
            openWorldHint: openWorldHint
        )
        self.readOnlyHint = readOnlyHint
        self.destructiveHint = destructiveHint
        self.idempotentHint = idempotentHint
        self.openWorldHint = openWorldHint
    }

    public static func humanizeToolName(_ raw: String) -> String {
        let upperAcronyms: Set<String> = ["fs", "pty", "id", "ui", "os", "mcp"]
        let words = raw.split(separator: "_").map { segment -> String in
            let lower = segment.lowercased()
            if lower == "proc" { return "Process" }
            if upperAcronyms.contains(lower) { return lower.uppercased() }
            return lower.prefix(1).uppercased() + lower.dropFirst()
        }
        return words.isEmpty ? raw : words.joined(separator: " ")
    }
}

public struct MCPToolInputSchema: Codable, Sendable, Equatable {
    public let type: String
    public let properties: [String: MCPToolProperty]
    public let required: [String]?
    public let additionalProperties: Bool?

    public init(
        type: String = "object",
        properties: [String: MCPToolProperty] = [:],
        required: [String]? = nil,
        additionalProperties: Bool? = false
    ) {
        self.type = type
        self.properties = properties
        self.required = required
        self.additionalProperties = additionalProperties
    }
}

public struct MCPToolProperty: Codable, Sendable, Equatable {
    public let type: String
    public let description: String
    public let `default`: AnyCodable?
    public let minimum: Int?
    public let maximum: Int?
    public let `enum`: [String]?

    public init(
        type: String,
        description: String,
        default: AnyCodable? = nil,
        minimum: Int? = nil,
        maximum: Int? = nil,
        enum: [String]? = nil
    ) {
        self.type = type
        self.description = description
        self.default = `default`
        self.minimum = minimum
        self.maximum = maximum
        self.enum = `enum`
    }
}

public struct CallToolResult: Codable, Sendable, Equatable {
    public let content: [MCPToolContent]
    public let isError: Bool

    public init(content: [MCPToolContent], isError: Bool = false) {
        self.content = content
        self.isError = isError
    }

    public static func text(_ text: String, isError: Bool = false) -> CallToolResult {
        CallToolResult(content: [MCPToolContent(type: "text", text: text)], isError: isError)
    }
}

public struct MCPToolContent: Codable, Sendable, Equatable {
    public let type: String
    public let text: String

    public init(type: String = "text", text: String) {
        self.type = type
        self.text = text
    }
}

// MARK: - Lightweight AnyCodable (Zero Dependencies)

public struct AnyCodable: Codable, @unchecked Sendable, Equatable {
    public let value: Any

    public init(_ value: Any) {
        self.value = value
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self.value = NSNull()
        } else if let boolVal = try? container.decode(Bool.self) {
            self.value = boolVal
        } else if let intVal = try? container.decode(Int64.self) {
            self.value = intVal
        } else if let doubleVal = try? container.decode(Double.self) {
            self.value = doubleVal
        } else if let strVal = try? container.decode(String.self) {
            self.value = strVal
        } else if let arrVal = try? container.decode([AnyCodable].self) {
            self.value = arrVal.map(\.value)
        } else if let dictVal = try? container.decode([String: AnyCodable].self) {
            self.value = dictVal.mapValues(\.value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported AnyCodable value")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch value {
        case is NSNull:
            try container.encodeNil()
        case let b as Bool:
            try container.encode(b)
        case let i as Int:
            try container.encode(Int64(i))
        case let i as Int64:
            try container.encode(i)
        case let d as Double:
            try container.encode(d)
        case let s as String:
            try container.encode(s)
        case let a as [Any]:
            try container.encode(a.map(AnyCodable.init))
        case let d as [String: Any]:
            try container.encode(d.mapValues(AnyCodable.init))
        default:
            try container.encodeNil()
        }
    }

    public static func == (lhs: AnyCodable, rhs: AnyCodable) -> Bool {
        String(describing: lhs.value) == String(describing: rhs.value)
    }
}

// MARK: - Redacted Ticket Response Model (Safe View for Model Egress & Tool Inspection)

public struct RedactedTicketResponse: Codable, Sendable, Equatable {
    public let ticketId: String
    public let action: String
    public let refId: String
    public let role: String?
    public let status: String
    public let targetDigest: String
    public let argumentsDigest: String
    public let createdAt: Double
    public let expiresAt: Double
    public let instructions: String

    enum CodingKeys: String, CodingKey {
        case ticketId = "ticket_id"
        case action
        case refId = "ref_id"
        case role
        case status
        case targetDigest = "target_digest"
        case argumentsDigest = "arguments_digest"
        case createdAt = "created_at"
        case expiresAt = "expires_at"
        case instructions
    }

    public init(
        ticketId: String,
        action: String,
        refId: String,
        role: String?,
        status: String,
        targetDigest: String,
        argumentsDigest: String,
        createdAt: Double,
        expiresAt: Double,
        instructions: String
    ) {
        self.ticketId = ticketId
        self.action = action
        self.refId = refId
        self.role = role
        self.status = status
        self.targetDigest = targetDigest
        self.argumentsDigest = argumentsDigest
        self.createdAt = createdAt
        self.expiresAt = expiresAt
        self.instructions = instructions
    }
}
