import Foundation

extension MCPServerEngine {
    // MARK: - Tool Dispatch

    internal func dispatchToolExecution(toolName: String, args: [String: Any]) throws -> [String: Any] {
        switch toolName {
        case "desktop_status":
            let status = try service.status()
            return ["ok": true, "command": "status", "data": try toJSONObject(status)]

        case "desktop_permissions":
            let prompt = (args["promptIfNeeded"] as? Bool) ?? false
            let perms = try service.permissions(promptIfNeeded: prompt)
            return ["ok": true, "command": "permissions", "data": try toJSONObject(perms)]

        case "desktop_list_apps":
            let apps = try service.listApplications()
            return ["ok": true, "command": "list_apps", "data": ["apps": try toJSONObject(apps)]]

        case "desktop_list_windows":
            let wins = try service.listWindows()
            return ["ok": true, "command": "list_windows", "data": ["windows": try toJSONObject(wins)]]

        case "desktop_snapshot":
            guard let app = args["app"] as? String else {
                throw ServiceError.missingArgument(argument: "app", usage: "Parameter 'app' is required")
            }
            let skeleton = (args["skeleton"] as? Bool) ?? false
            let maxDepth = (args["max_depth"] as? Int) ?? (args["maxDepth"] as? Int) ?? 12
            let rawMaxElements = (args["max_elements"] as? Int) ?? (args["maxElements"] as? Int) ?? SnapshotOptions.maxElementsCap
            let maxElements = min(max(rawMaxElements, 1), SnapshotOptions.maxElementsCap)
            let windowId = (args["window"] as? String) ?? (args["windowId"] as? String)
            let session = (args["session_id"] as? String) ?? (args["sessionId"] as? String)
            let snap = try service.snapshot(
                app: app,
                options: SnapshotOptions(
                    skeleton: skeleton,
                    maxDepth: maxDepth,
                    maxElementCount: maxElements,
                    targetWindowId: windowId
                ),
                sessionId: session
            )
            return ["ok": true, "command": "snapshot", "data": try toJSONObject(snap)]

        case "desktop_click":
            guard let ref = args["ref"] as? String ?? args["refId"] as? String else {
                throw ServiceError.missingArgument(argument: "ref", usage: "Parameter 'ref' is required")
            }
            let ticket = args["approval_ticket"] as? String ?? args["approvalTicket"] as? String
            let session = args["session_id"] as? String ?? args["sessionId"] as? String
            let headed = (args["headed"] as? Bool) ?? false

            if let ticketId = ticket {
                let res = try service.executeTicket(
                    ticketId: ticketId,
                    expectedAction: "click",
                    expectedRefId: ref,
                    expectedArguments: ["refId": ref, "headed": String(headed)],
                    sessionId: session,
                    callerId: brokerContext?.conversationId,
                    spaceId: brokerContext?.spaceId
                )
                return ["ok": true, "command": "click", "data": try toJSONObject(res)]
            }

            let result = try service.click(refId: ref, headed: headed, sessionId: session)
            switch result {
            case .executed(let actionRes):
                return ["ok": true, "command": "click", "data": try toJSONObject(actionRes)]
            case .approvalRequired(let ticketObj):
                return [
                    "ok": false,
                    "status": "approval_required",
                    "ticketId": ticketObj.ticketId,
                    "ticket_id": ticketObj.ticketId,
                    "action": ticketObj.action,
                    "refId": ticketObj.refId,
                    "ref_id": ticketObj.refId,
                    "targetDigest": ticketObj.targetDigest,
                    "target_digest": ticketObj.targetDigest,
                    "message": "Action '\(ticketObj.action)' requires approval before execution.",
                    "expiresAt": ticketObj.expiresAt,
                    "expires_at": ticketObj.expiresAt,
                    "instructions": CorridorIdentity.approveInstruction(ticketId: ticketObj.ticketId),
                    "approval_scope": ticketObj.metadata["approvalScope"] ?? "action",
                    "scope_note": CorridorIdentity.approvalScopeNote(scope: ticketObj.metadata["approvalScope"], app: ticketObj.metadata["approvalApp"])
                ]
            }

        case "desktop_type":
            guard let ref = args["ref"] as? String ?? args["refId"] as? String,
                  let text = args["text"] as? String else {
                throw ServiceError.missingArgument(argument: "ref/text", usage: "Parameters 'ref' and 'text' are required")
            }
            let clearFirst = (args["clearFirst"] as? Bool) ?? (args["clear"] as? Bool) ?? false
            let ticket = args["approval_ticket"] as? String ?? args["approvalTicket"] as? String
            let session = args["session_id"] as? String ?? args["sessionId"] as? String

            if let ticketId = ticket {
                let res = try service.executeTicket(
                    ticketId: ticketId,
                    expectedAction: "type",
                    expectedRefId: ref,
                    expectedArguments: ["refId": ref, "text": text, "clearExisting": String(clearFirst)],
                    sessionId: session,
                    callerId: brokerContext?.conversationId,
                    spaceId: brokerContext?.spaceId
                )
                return ["ok": true, "command": "type", "data": try toJSONObject(res)]
            }

            let result = try service.type(
                refId: ref,
                text: text,
                options: TypeOptions(clearExisting: clearFirst),
                sessionId: session
            )
            switch result {
            case .executed(let actionRes):
                return ["ok": true, "command": "type", "data": try toJSONObject(actionRes)]
            case .approvalRequired(let ticketObj):
                return [
                    "ok": false,
                    "status": "approval_required",
                    "ticketId": ticketObj.ticketId,
                    "ticket_id": ticketObj.ticketId,
                    "action": ticketObj.action,
                    "refId": ticketObj.refId,
                    "ref_id": ticketObj.refId,
                    "targetDigest": ticketObj.targetDigest,
                    "target_digest": ticketObj.targetDigest,
                    "message": "Action '\(ticketObj.action)' requires approval before execution.",
                    "expiresAt": ticketObj.expiresAt,
                    "expires_at": ticketObj.expiresAt,
                    "instructions": CorridorIdentity.approveInstruction(ticketId: ticketObj.ticketId),
                    "approval_scope": ticketObj.metadata["approvalScope"] ?? "action",
                    "scope_note": CorridorIdentity.approvalScopeNote(scope: ticketObj.metadata["approvalScope"], app: ticketObj.metadata["approvalApp"])
                ]
            }

        case "desktop_set_value":
            guard let ref = args["ref"] as? String ?? args["refId"] as? String,
                  let val = args["value"] as? String else {
                throw ServiceError.missingArgument(argument: "ref/value", usage: "Parameters 'ref' and 'value' are required")
            }
            let ticket = args["approval_ticket"] as? String ?? args["approvalTicket"] as? String
            let session = args["session_id"] as? String ?? args["sessionId"] as? String

            if let ticketId = ticket {
                let res = try service.executeTicket(
                    ticketId: ticketId,
                    expectedAction: "set-value",
                    expectedRefId: ref,
                    expectedArguments: ["refId": ref, "value": val],
                    sessionId: session,
                    callerId: brokerContext?.conversationId,
                    spaceId: brokerContext?.spaceId
                )
                return ["ok": true, "command": "set_value", "data": try toJSONObject(res)]
            }

            let result = try service.setValue(refId: ref, value: val, sessionId: session)
            switch result {
            case .executed(let actionRes):
                return ["ok": true, "command": "set_value", "data": try toJSONObject(actionRes)]
            case .approvalRequired(let ticketObj):
                return [
                    "ok": false,
                    "status": "approval_required",
                    "ticketId": ticketObj.ticketId,
                    "ticket_id": ticketObj.ticketId,
                    "action": ticketObj.action,
                    "refId": ticketObj.refId,
                    "ref_id": ticketObj.refId,
                    "targetDigest": ticketObj.targetDigest,
                    "target_digest": ticketObj.targetDigest,
                    "message": "Action '\(ticketObj.action)' requires approval before execution.",
                    "expiresAt": ticketObj.expiresAt,
                    "expires_at": ticketObj.expiresAt,
                    "instructions": CorridorIdentity.approveInstruction(ticketId: ticketObj.ticketId),
                    "approval_scope": ticketObj.metadata["approvalScope"] ?? "action",
                    "scope_note": CorridorIdentity.approvalScopeNote(scope: ticketObj.metadata["approvalScope"], app: ticketObj.metadata["approvalApp"])
                ]
            }

        case "desktop_press":
            guard let combo = args["combo"] as? String ?? args["keys"] as? String,
                  let app = args["app"] as? String else {
                throw ServiceError.missingArgument(argument: "combo/app", usage: "Parameters 'combo' and 'app' are required")
            }
            let win = args["window"] as? String ?? args["windowId"] as? String
            let ticket = args["approval_ticket"] as? String ?? args["approvalTicket"] as? String

            if let ticketId = ticket {
                let res = try service.executeTicket(
                    ticketId: ticketId,
                    expectedAction: "press",
                    expectedRefId: nil,
                    expectedArguments: ["combo": combo, "app": app, "windowId": win ?? ""],
                    sessionId: nil,
                    callerId: brokerContext?.conversationId,
                    spaceId: brokerContext?.spaceId
                )
                return ["ok": true, "command": "press", "data": try toJSONObject(res)]
            }

            let result = try service.press(combo: combo, app: app, windowId: win, sessionId: nil)
            switch result {
            case .executed(let actionRes):
                return ["ok": true, "command": "press", "data": try toJSONObject(actionRes)]
            case .approvalRequired(let ticketObj):
                return [
                    "ok": false,
                    "status": "approval_required",
                    "ticketId": ticketObj.ticketId,
                    "ticket_id": ticketObj.ticketId,
                    "action": ticketObj.action,
                    "refId": ticketObj.refId,
                    "ref_id": ticketObj.refId,
                    "targetDigest": ticketObj.targetDigest,
                    "target_digest": ticketObj.targetDigest,
                    "message": "Action '\(ticketObj.action)' requires approval before execution.",
                    "expiresAt": ticketObj.expiresAt,
                    "expires_at": ticketObj.expiresAt,
                    "instructions": CorridorIdentity.approveInstruction(ticketId: ticketObj.ticketId),
                    "approval_scope": ticketObj.metadata["approvalScope"] ?? "action",
                    "scope_note": CorridorIdentity.approvalScopeNote(scope: ticketObj.metadata["approvalScope"], app: ticketObj.metadata["approvalApp"])
                ]
            }

        case "desktop_focus":
            guard let ref = args["ref"] as? String ?? args["refId"] as? String else {
                throw ServiceError.missingArgument(argument: "ref", usage: "Parameter 'ref' is required")
            }
            let ticket = args["approval_ticket"] as? String ?? args["approvalTicket"] as? String
            let session = args["session_id"] as? String ?? args["sessionId"] as? String
            if let ticketId = ticket {
                let res = try service.executeTicket(
                    ticketId: ticketId,
                    expectedAction: "focus",
                    expectedRefId: ref,
                    expectedArguments: ["refId": ref],
                    sessionId: session,
                    callerId: brokerContext?.conversationId,
                    spaceId: brokerContext?.spaceId
                )
                return ["ok": true, "command": "focus", "data": try toJSONObject(res)]
            }
            let result = try service.focus(refId: ref, sessionId: session)
            switch result {
            case .executed(let actionRes):
                return ["ok": true, "command": "focus", "data": try toJSONObject(actionRes)]
            case .approvalRequired(let ticketObj):
                return [
                    "ok": false,
                    "status": "approval_required",
                    "ticketId": ticketObj.ticketId,
                    "ticket_id": ticketObj.ticketId,
                    "action": ticketObj.action,
                    "refId": ticketObj.refId,
                    "ref_id": ticketObj.refId,
                    "targetDigest": ticketObj.targetDigest,
                    "target_digest": ticketObj.targetDigest,
                    "message": "Action '\(ticketObj.action)' requires approval before execution.",
                    "expiresAt": ticketObj.expiresAt,
                    "expires_at": ticketObj.expiresAt,
                    "instructions": CorridorIdentity.approveInstruction(ticketId: ticketObj.ticketId),
                    "approval_scope": ticketObj.metadata["approvalScope"] ?? "action",
                    "scope_note": CorridorIdentity.approvalScopeNote(scope: ticketObj.metadata["approvalScope"], app: ticketObj.metadata["approvalApp"])
                ]
            }

        case "desktop_approve_ticket":
            throw ServiceError.unsupportedOperation(
                operation: "desktop_approve_ticket",
                reason: "This server cannot approve its own tickets. Next: a person runs \(CorridorIdentity.command) approve <ticketId>, then retries with approval_ticket."
            )

        case "desktop_reject_ticket":
            guard let ticketId = args["ticket_id"] as? String ?? args["ticketId"] as? String else {
                throw ServiceError.missingArgument(argument: "ticket_id", usage: "Parameter 'ticket_id' is required")
            }
            let rejectedBy = args["rejected_by"] as? String ?? args["rejectedBy"] as? String
            let reason = args["reason"] as? String
            let ticket = try service.rejectTicket(ticketId: ticketId, rejectedBy: rejectedBy, reason: reason)
            return ["ok": true, "command": "reject_ticket", "data": try toJSONObject(ticket)]

        case "desktop_get_ticket":
            guard let ticketId = args["ticket_id"] as? String ?? args["ticketId"] as? String else {
                throw ServiceError.missingArgument(argument: "ticket_id", usage: "Parameter 'ticket_id' is required")
            }
            guard let ticket = try service.getTicket(ticketId: ticketId) else {
                throw ServiceError.ticketNotFound(ticketId: ticketId)
            }
            let redacted = RedactedTicketResponse(
                ticketId: ticket.ticketId,
                action: ticket.action,
                refId: ticket.refId,
                role: ticket.locator.role,
                status: ticket.status.rawValue,
                targetDigest: ticket.targetDigest,
                argumentsDigest: ticket.argumentsDigest,
                createdAt: ticket.createdAt,
                expiresAt: ticket.expiresAt,
                instructions: CorridorIdentity.approveInstruction(ticketId: ticket.ticketId)
            )
            return ["ok": true, "command": "get_ticket", "data": try toJSONObject(redacted)]

        case "desktop_diff_snapshots":
            guard let app = args["app"] as? String else {
                throw ServiceError.missingArgument(argument: "app", usage: "Parameter 'app' is required")
            }
            let session = args["session_id"] as? String ?? args["sessionId"] as? String
            let snapshot = try service.snapshot(app: app, options: .default, sessionId: session)
            if let diff = snapshot.diff {
                return ["ok": true, "command": "diff_snapshots", "data": try toJSONObject(diff)]
            } else {
                return ["ok": true, "command": "diff_snapshots", "data": [
                    "summary": "First snapshot captured for '\(app)' (\(snapshot.elementCount) elements). No prior snapshot to diff against.",
                    "base_snapshot_id": "",
                    "target_snapshot_id": snapshot.snapshotId,
                    "added_elements": [] as [String],
                    "removed_ref_ids": [] as [String],
                    "modified_elements": [] as [String]
                ]]
            }

        case "desktop_find_elements":
            guard let app = args["app"] as? String else {
                throw ServiceError.missingArgument(argument: "app", usage: "Parameter 'app' is required")
            }
            let session = args["session_id"] as? String ?? args["sessionId"] as? String
            let role = args["role"] as? String
            let text = args["text"] as? String
            let val = args["value"] as? String
            let identifier = args["identifier"] as? String
            let rawLimit = (args["limit"] as? NSNumber)?.intValue ?? 25
            let limit = min(max(rawLimit, 1), 200)

            let snapshot = try service.snapshot(app: app, options: .default, sessionId: session)
            let criteria = ElementQueryCriteria(
                role: role,
                titleContains: text,
                descContains: text,
                valueContains: val,
                identifier: identifier,
                maxResults: limit
            )
            let results = service.queryElements(snapshot: snapshot, criteria: criteria)
            return ["ok": true, "command": "find_elements", "data": try toJSONObject(results)]

        case "desktop_verify_state":
            guard let ref = args["ref"] as? String ?? args["refId"] as? String else {
                throw ServiceError.missingArgument(argument: "ref", usage: "Parameter 'ref' is required")
            }
            let expectedRole = args["expected_role"] as? String ?? args["expectedRole"] as? String
            let expectedValue = args["expected_value"] as? String ?? args["expectedValue"] as? String
            let expectedDesc = args["expected_desc"] as? String ?? args["expectedDesc"] as? String
            let session = args["session_id"] as? String ?? args["sessionId"] as? String

            let verifyResult = try service.verifyState(
                refId: ref,
                expectedRole: expectedRole,
                expectedValue: expectedValue,
                expectedDesc: expectedDesc,
                sessionId: session
            )
            return ["ok": true, "command": "verify_state", "data": try toJSONObject(verifyResult)]

        case "desktop_session_status":
            let session = args["session_id"] as? String ?? args["sessionId"] as? String ?? "default"
            let status = try service.getSessionControlStatus(sessionId: session)
            return ["ok": true, "command": "session_status", "data": try toJSONObject(status)]

        case "desktop_human_takeover":
            guard let action = args["action"] as? String else {
                throw ServiceError.missingArgument(argument: "action", usage: "'action' ('initiate' or 'release') is required")
            }
            let session = args["session_id"] as? String ?? args["sessionId"] as? String ?? "default"
            let operatorId = args["operator_id"] as? String ?? args["operatorId"] as? String ?? "human_operator"
            let reason = args["reason"] as? String
            let checkpoint = args["checkpoint"] as? String

            if action.lowercased() == "initiate" || action.lowercased() == "takeover" {
                let rec = try service.initiateTakeover(sessionId: session, operatorId: operatorId, reason: reason)
                return ["ok": true, "command": "human_takeover", "data": try toJSONObject(rec)]
            } else if action.lowercased() == "release" {
                let rec = try service.releaseTakeover(sessionId: session, checkpoint: checkpoint)
                return ["ok": true, "command": "human_takeover", "data": try toJSONObject(rec)]
            } else {
                throw ServiceError.invalidParameter(parameter: "action", reason: "Action must be 'initiate' or 'release'")
            }

        default:
            try PermissionGrantLedger.assertNoMCPGrantMutation(toolName: toolName)
            if let pack = extensionPack, pack.handlesTool(toolName) {
                guard ProcessInfo.processInfo.environment["CORRIDOR_DISABLE_COMMANDER"] != "1" else {
                    throw CommanderError.profileToolDisabled(toolName)
                }
                return try pack.dispatchTool(toolName: toolName, args: args)
            }
            if CommanderToolNames.allSet.contains(toolName) || CommanderMemoryToolNames.allSet.contains(toolName) {
                throw CommanderError.profileToolDisabled(toolName)
            }
            throw ServiceError.unsupportedOperation(operation: toolName, reason: "Tool '\(toolName)' is not recognized.")
        }
    }
}
