import Foundation

public final class MCPServerEngine: @unchecked Sendable {
    public enum ServerState: Sendable {
        case uninitialized
        case initializing
        case initialized
        case shutdown
    }

    internal let service: DesktopServiceProtocol
    internal let extensionPack: MCPExtensionToolPack?
    private let toolFilter: MCPToolFilter?
    public let brokerContext: BrokerContext?
    public let auditEmitter: AuditEmitterProtocol?
    private let inputHandle: FileHandle
    private let outputHandle: FileHandle
    private let errorHandle: FileHandle
    private var state: ServerState = .uninitialized
    private let lock = NSLock()

    public init(
        service: DesktopServiceProtocol,
        extensionPack: MCPExtensionToolPack? = nil,
        toolFilter: MCPToolFilter? = nil,
        brokerContext: BrokerContext? = nil,
        auditEmitter: AuditEmitterProtocol? = nil,
        inputHandle: FileHandle = .standardInput,
        outputHandle: FileHandle = .standardOutput,
        errorHandle: FileHandle = .standardError
    ) {
        self.service = service
        self.extensionPack = extensionPack
        self.brokerContext = brokerContext
        self.auditEmitter = auditEmitter
        if let tf = toolFilter {
            self.toolFilter = tf
        } else if let bc = brokerContext {
            self.toolFilter = BrokerAllowlistGate(policy: bc.effectivePolicy)
        } else {
            self.toolFilter = nil
        }
        self.inputHandle = inputHandle
        self.outputHandle = outputHandle
        self.errorHandle = errorHandle
    }

    // MARK: - Stdio Execution Loop

    public func run() {
        logDiagnostic("Starting MCPServerEngine on standard input/output...")
        var buffer = Data()

        while state != .shutdown {
            let chunk = inputHandle.availableData
            if chunk.isEmpty {
                logDiagnostic("Standard input EOF reached. Exiting engine loop.")
                break
            }
            buffer.append(chunk)

            while let newlineIndex = buffer.firstIndex(of: 0x0A) {
                var lineData = buffer.subdata(in: 0..<newlineIndex)
                buffer.removeSubrange(0...newlineIndex)

                // Strip optional trailing \r (CRLF support)
                if lineData.last == 0x0D {
                    lineData.removeLast()
                }

                guard !lineData.isEmpty else { continue }

                if let responseData = processMessage(data: lineData) {
                    writeStdoutFrame(responseData)
                }
            }
        }
    }

    // MARK: - In-Memory Synchronous Message Processing (Hermetic Test API)

    public func processMessage(data: Data) -> Data? {
        guard let jsonObject = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return encodeResponse(JSONRPCResponse(id: .null, error: .parseError))
        }

        guard let jsonrpc = jsonObject["jsonrpc"] as? String, jsonrpc == "2.0",
              let method = jsonObject["method"] as? String else {
            let rawId = extractId(from: jsonObject)
            return encodeResponse(JSONRPCResponse(id: rawId, error: .invalidRequest))
        }

        let id = extractId(from: jsonObject)
        let isNotification = (jsonObject["id"] == nil)

        // Notification absorption (silent, no response on stdout)
        if isNotification {
            handleNotification(method: method, params: jsonObject["params"] as? [String: Any])
            return nil
        }

        // Protocol Lifecycle State Validation
        if state == .uninitialized && method != "initialize" && method != "ping" {
            return encodeResponse(JSONRPCResponse(id: id, error: .serverNotInitialized))
        }

        switch method {
        case "initialize":
            return handleInitialize(id: id, params: jsonObject["params"] as? [String: Any])
        case "ping":
            return handlePing(id: id)
        case "tools/list":
            return handleToolsList(id: id)
        case "tools/call":
            let params = jsonObject["params"] as? [String: Any] ?? [:]
            return handleToolsCall(id: id, params: params)
        default:
            return encodeResponse(JSONRPCResponse(id: id, error: .methodNotFound(method)))
        }
    }

    // MARK: - RPC Method Handlers

    private func handleInitialize(id: JSONRPCId?, params: [String: Any]?) -> Data? {
        lock.lock()
        state = .initializing
        lock.unlock()

        let requestedVersion = params?["protocolVersion"] as? String
        let supportedVersions = ["2025-06-18", "2024-11-05"]
        let negotiatedVersion: String
        if let requested = requestedVersion, supportedVersions.contains(requested) {
            negotiatedVersion = requested
        } else if let requested = requestedVersion, requested >= "2025-06-18" {
            negotiatedVersion = "2025-06-18"
        } else {
            negotiatedVersion = "2024-11-05"
        }

        let result: [String: Any] = [
            "protocolVersion": negotiatedVersion,
            "capabilities": [
                "tools": [
                    "listChanged": false
                ]
            ],
            "serverInfo": [
                "name": CorridorIdentity.packageId,
                "title": CorridorIdentity.displayName,
                "version": CorridorIdentity.version,
                "websiteUrl": CorridorIdentity.page,
                "icons": CorridorIdentity.serverIcons
            ],
            "instructions": "Handshake: \(CorridorIdentity.handshake). \(CorridorIdentity.displayName) is a free local Mac accessibility MCP server. The command is \(CorridorIdentity.command). Page: \(CorridorIdentity.page). It starts with no account and no broker file. Typing is enabled. Use desktop_snapshot to capture element references (@ref IDs), and interact using desktop_click, desktop_type, desktop_set_value, desktop_press, or desktop_focus. Mutating actions require a human approval ticket. A person runs \(CorridorIdentity.command) approve <ticketId>, then the caller retries with approval_ticket. MCP tools cannot approve tickets; a person approves in the Permissions Dashboard or with \(CorridorIdentity.command) approve. Any program with shell access as this Mac user can do what that user can, so do not give agents unsupervised shell access if approvals matter. Destructive shortcuts stay blocked."
        ]
        return encodeDictionaryResponse(id: id, result: result)
    }

    private func handleNotification(method: String, params: [String: Any]?) {
        switch method {
        case "notifications/initialized", "initialized":
            logDiagnostic("Received initialized notification. Server is active.")
            lock.lock()
            state = .initialized
            lock.unlock()
        case "notifications/cancelled", "$/cancelRequest":
            logDiagnostic("Request cancellation received.")
        default:
            logDiagnostic("Absorbed notification: \(method)")
        }
    }

    private func handlePing(id: JSONRPCId?) -> Data? {
        return encodeDictionaryResponse(id: id, result: [:])
    }

    private func handleToolsList(id: JSONRPCId?) -> Data? {
        var tools = ToolRegistry.allTools
        if let pack = extensionPack {
            tools.append(contentsOf: pack.tools)
        }
        if let filter = toolFilter {
            tools = tools.filter { filter.isToolAllowed($0.name) }
        }

        guard let encodedTools = try? JSONEncoder().encode(tools),
              let toolsObj = try? JSONSerialization.jsonObject(with: encodedTools) else {
            return encodeResponse(JSONRPCResponse(id: id, error: .internalError("Failed to serialize tools registry")))
        }

        return encodeDictionaryResponse(id: id, result: ["tools": toolsObj])
    }

    private func handleToolsCall(id: JSONRPCId?, params: [String: Any]) -> Data? {
        guard let rawName = params["name"] as? String else {
            return encodeResponse(JSONRPCResponse(id: id, error: .invalidParams("Missing required 'name' field in tools/call")))
        }

        let canonicalName = canonicalizeToolName(rawName)
        let args = params["arguments"] as? [String: Any] ?? [:]
        let refId = args["ref"] as? String ?? args["refId"] as? String
        let targetDigest = args["targetDigest"] as? String ?? args["target_digest"] as? String
        let startTime = Date().timeIntervalSince1970

        // 1. Enforce broker allowlist / kill switch / budget if filter is present
        if let gate = toolFilter as? BrokerAllowlistGate {
            switch gate.evaluateToolCall(canonicalName) {
            case .denied(let reason):
                _ = try? auditEmitter?.emit(
                    eventType: .toolFailed,
                    toolName: canonicalName,
                    action: toolNameToGenericAction(canonicalName),
                    context: brokerContext,
                    refId: refId,
                    targetDigest: targetDigest,
                    arguments: args,
                    outcome: "denied",
                    errorCode: reason.errorCode,
                    executionTimeMs: 0,
                    sanitizedSummary: nil
                )
                return encodeToolResult(id: id, isError: true, payload: [
                    "ok": false,
                    "error": [
                        "code": reason.errorCode,
                        "message": reason.message
                    ],
                    "error_code": reason.errorCode,
                    "message": reason.message
                ])
            case .allowed:
                break
            }
        } else if let filter = toolFilter, !filter.isToolAllowed(canonicalName) {
            _ = try? auditEmitter?.emit(
                eventType: .toolFailed,
                toolName: canonicalName,
                action: toolNameToGenericAction(canonicalName),
                context: brokerContext,
                refId: refId,
                targetDigest: targetDigest,
                arguments: args,
                outcome: "denied",
                errorCode: "TOOL_NOT_ALLOWLISTED",
                executionTimeMs: 0,
                sanitizedSummary: nil
            )
            return encodeToolResult(id: id, isError: true, payload: [
                "ok": false,
                "error": [
                    "code": "TOOL_NOT_ALLOWLISTED",
                    "message": "Tool '\(rawName)' is not in the broker allowlist. Next: add it to the file named by LACONIQ_MCP_BROKER_CONTEXT, or unset that variable and start again. \(CorridorIdentity.displayName) starts without a broker file."
                ],
                "error_code": "TOOL_NOT_ALLOWLISTED",
                "message": "Tool '\(rawName)' is not in the broker allowlist. Next: add it to the file named by LACONIQ_MCP_BROKER_CONTEXT, or unset that variable and start again. \(CorridorIdentity.displayName) starts without a broker file."
            ])
        }

        // 2. Emit tool.requested before execution (Fail-closed on audit write failure)
        if let emitter = auditEmitter {
            do {
                try emitter.emit(
                    eventType: .toolRequested,
                    toolName: canonicalName,
                    action: toolNameToGenericAction(canonicalName),
                    context: brokerContext,
                    refId: refId,
                    targetDigest: targetDigest,
                    arguments: args,
                    outcome: "requested",
                    errorCode: nil,
                    executionTimeMs: nil,
                    sanitizedSummary: nil
                )
            } catch {
                return encodeToolResult(id: id, isError: true, payload: [
                    "ok": false,
                    "error": [
                        "code": "AUDIT_RECORDING_FAILED",
                        "message": "Audit logging is unavailable: \(error.localizedDescription) Next: fix the audit directory so this user can write it, then start again. The action was not run."
                    ],
                    "error_code": "AUDIT_RECORDING_FAILED",
                    "message": "Audit logging is unavailable: \(error.localizedDescription) Next: fix the audit directory so this user can write it, then start again. The action was not run."
                ])
            }
        }

        do {
            let resultPayload = try dispatchToolExecution(toolName: canonicalName, args: args)
            let elapsedMs = (Date().timeIntervalSince1970 - startTime) * 1000.0

            if let emitter = auditEmitter {
                do {
                    try emitter.emit(
                        eventType: .toolCompleted,
                        toolName: canonicalName,
                        action: toolNameToGenericAction(canonicalName),
                        context: brokerContext,
                        refId: refId,
                        targetDigest: targetDigest,
                        arguments: args,
                        outcome: "completed",
                        errorCode: nil,
                        executionTimeMs: elapsedMs,
                        sanitizedSummary: extractSanitizedSummary(canonicalName: canonicalName, payload: resultPayload)
                    )
                } catch {
                    return encodeToolResult(id: id, isError: true, payload: [
                        "ok": false,
                        "error": [
                            "code": "AUDIT_RECORDING_FAILED",
                            "message": "The desktop action ran, but the audit record could not be written. Check the screen before retrying. Next: fix audit-file permissions for this user. Do not retry until you know whether the action already happened.",
                            "uncertain_outcome": true,
                            "retryable": false
                        ],
                        "error_code": "AUDIT_RECORDING_FAILED",
                        "uncertain_outcome": true,
                        "retryable": false,
                        "message": "The desktop action ran, but the audit record could not be written. Check the screen before retrying. Next: fix audit-file permissions for this user. Do not retry until you know whether the action already happened."
                    ])
                }
            }

            return encodeToolResult(id: id, isError: false, payload: resultPayload)
        } catch {
            let elapsedMs = (Date().timeIntervalSince1970 - startTime) * 1000.0
            let (code, message) = mapServiceError(error)

            _ = try? auditEmitter?.emit(
                eventType: .toolFailed,
                toolName: canonicalName,
                action: toolNameToGenericAction(canonicalName),
                context: brokerContext,
                refId: refId,
                targetDigest: targetDigest,
                arguments: args,
                outcome: "failed",
                errorCode: code,
                executionTimeMs: elapsedMs,
                sanitizedSummary: nil
            )

            var errPayload: [String: Any] = [
                "ok": false,
                "error": [
                    "code": code,
                    "message": message
                ],
                "error_code": code,
                "message": message
            ]
            if case ServiceError.auditRecordingFailed(_, let uncertain) = error, uncertain {
                var errObj = errPayload["error"] as? [String: Any] ?? [:]
                errObj["uncertain_outcome"] = true
                errObj["retryable"] = false
                errPayload["error"] = errObj
                errPayload["uncertain_outcome"] = true
                errPayload["retryable"] = false
            }

            // Structured tool error disposition: isError: true inside standard result shape
            return encodeToolResult(id: id, isError: true, payload: errPayload)
        }
    }

    // MARK: - Framing & Output Helpers

    private func encodeToolResult(id: JSONRPCId?, isError: Bool, payload: [String: Any]) -> Data? {
        guard let textData = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
              let textString = String(data: textData, encoding: .utf8) else {
            return encodeResponse(JSONRPCResponse(id: id, error: .internalError("Failed to serialize tool payload")))
        }

        let resultDict: [String: Any] = [
            "content": [
                [
                    "type": "text",
                    "text": textString
                ]
            ],
            "isError": isError
        ]
        return encodeDictionaryResponse(id: id, result: resultDict)
    }

    private func encodeDictionaryResponse(id: JSONRPCId?, result: [String: Any]) -> Data? {
        let envelope: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id?.rawValue ?? NSNull(),
            "result": result
        ]
        return try? JSONSerialization.data(withJSONObject: envelope, options: [.sortedKeys])
    }

    private func encodeResponse(_ response: JSONRPCResponse) -> Data? {
        return try? JSONEncoder().encode(response)
    }

    private func writeStdoutFrame(_ data: Data) {
        outputHandle.write(data)
        outputHandle.write(Data([0x0A])) // Single LF delimiter
    }

    private func logDiagnostic(_ message: String) {
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let line = "[LACONIQ_MCP] [\(timestamp)] \(message)\n"
        errorHandle.write(Data(line.utf8))
    }

    private func extractId(from dict: [String: Any]) -> JSONRPCId? {
        guard let raw = dict["id"] else { return nil }
        if raw is NSNull { return .null }
        if let s = raw as? String { return .string(s) }
        if let n = raw as? NSNumber { return .number(n.int64Value) }
        return .null
    }

    private func canonicalizeToolName(_ name: String) -> String {
        let normalized = name.replacingOccurrences(of: "-", with: "_")
        if CommanderToolNames.allSet.contains(normalized) { return normalized }
        if CommanderMemoryToolNames.allSet.contains(normalized) { return normalized }
        if extensionPack?.handlesTool(normalized) == true { return normalized }
        let lower = normalized.lowercased()
        if lower.hasPrefix("corridor_grant") || lower.hasPrefix("corridor_permission") || lower == "grants_write" {
            return lower
        }
        if name.hasPrefix("desktop_") { return name }
        return "desktop_\(normalized)"
    }

    internal func toJSONObject<T: Encodable>(_ item: T) throws -> Any {
        let data = try JSONEncoder().encode(item)
        return try JSONSerialization.jsonObject(with: data)
    }

    private func mapServiceError(_ error: Error) -> (code: String, message: String) {
        if let pErr = error as? PermissionGrantError {
            return (pErr.code.rawValue, pErr.reason)
        }
        if let mErr = error as? WorkspaceMemoryError {
            return (mErr.code.rawValue, mErr.reason)
        }
        if let cmdErr = error as? CommanderError {
            return (cmdErr.code.rawValue, cmdErr.reason)
        }
        if let remErr = error as? RemoteError {
            return (remErr.code.rawValue, remErr.reason)
        }
        if let serr = error as? ServiceError {
            return (serr.code, serr.localizedDescription)
        }
        if let aerr = error as? ApprovalError {
            let serr = ServiceError.from(approvalError: aerr)
            return (serr.code, serr.localizedDescription)
        }
        if let rerr = error as? ReferenceStoreError {
            let serr = ServiceError.from(refStoreError: rerr)
            return (serr.code, serr.localizedDescription)
        }
        if let derr = error as? DriverError {
            let serr = ServiceError.from(driverError: derr)
            return (serr.code, serr.localizedDescription)
        }
        return ("INTERNAL_ERROR", error.localizedDescription)
    }

    private func toolNameToGenericAction(_ toolName: String) -> String {
        if toolName.hasPrefix("desktop_") {
            return String(toolName.dropFirst("desktop_".count))
        }
        return toolName
    }

    private func extractSanitizedSummary(canonicalName: String, payload: [String: Any]) -> [String: String]? {
        if canonicalName == "desktop_snapshot", let data = payload["data"] as? [String: Any] {
            var summary: [String: String] = [:]
            if let count = data["elementCount"] as? Int ?? data["element_count"] as? Int {
                summary["element_count"] = "\(count)"
            }
            if let depth = data["maxDepth"] as? Int ?? data["max_depth"] as? Int {
                summary["max_depth"] = "\(depth)"
            }
            if let app = data["app"] as? String {
                summary["app"] = app
            }
            return summary.isEmpty ? nil : summary
        }
        return nil
    }
}
