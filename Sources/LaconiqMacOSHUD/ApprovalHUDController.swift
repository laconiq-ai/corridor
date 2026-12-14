#if os(macOS)
import AppKit
import CoreGraphics
import Foundation
import LaconiqCore

/// Floating non-activating macOS approval HUD for `LaconIQ Corridor`.
/// Protected against screen capture (`sharingType = .none`), synthetic keyboard Approve triggers,
/// synthetic `CGEvent` injection, and pre-queued clickjacking (`600ms` arming gate), while providing
/// full VoiceOver announcements (`NSAccessibilityProtocol`), Increase Contrast borders, and `Escape` Reject.
public final class ApprovalHUDController: ApprovalHUDPresenter, @unchecked Sendable {
    private var activeSessions: [String: PromptSession] = [:]

    public init() {}

    public func presentApprovalPrompt(
        ticket: ApprovalTicket,
        operatorLabel: String?,
        decisionHandler: @escaping @Sendable (_ approved: Bool, _ actor: String, _ reason: String?) -> Void
    ) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let existing = self.activeSessions.removeValue(forKey: ticket.ticketId) {
                existing.dismissSilently()
            }
            let session = PromptSession(
                ticket: ticket,
                operatorLabel: operatorLabel,
                controller: self,
                decisionHandler: decisionHandler
            )
            self.activeSessions[ticket.ticketId] = session
            session.present()
        }
    }

    public func dismissPrompt(ticketId: String) {
        DispatchQueue.main.async { [weak self] in
            guard let session = self?.activeSessions.removeValue(forKey: ticketId) else {
                return
            }
            session.dismissSilently()
        }
    }

    fileprivate func sessionDidResolve(ticketId: String) {
        activeSessions.removeValue(forKey: ticketId)
    }
}

private final class PromptSession: NSObject {
    private let ticketId: String
    private let ticketAction: String
    private let panel: NSPanel
    private let statusLabel: NSTextField
    private let approveButton: NSButton
    private let decisionHandler: @Sendable (_ approved: Bool, _ actor: String, _ reason: String?) -> Void
    private weak var controller: ApprovalHUDController?
    private var presentedAt: Double = .infinity
    private var hasResolved = false

    init(
        ticket: ApprovalTicket,
        operatorLabel: String?,
        controller: ApprovalHUDController,
        decisionHandler: @escaping @Sendable (_ approved: Bool, _ actor: String, _ reason: String?) -> Void
    ) {
        self.ticketId = ticket.ticketId
        self.ticketAction = Self.normalizedText(ticket.action, fallback: "action")
        self.controller = controller
        self.decisionHandler = decisionHandler
        self.statusLabel = NSTextField(labelWithString: "Arming physical approval button (600ms)...")
        self.approveButton = NSButton(title: "Approve", target: nil, action: nil)

        let panelRect = NSRect(x: 0, y: 0, width: 440, height: 248)
        let hudPanel = NSPanel(
            contentRect: panelRect,
            styleMask: [.titled, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        hudPanel.title = "\(CorridorIdentity.displayName) Approval Request"
        hudPanel.setAccessibilityRole(.window)
        hudPanel.setAccessibilitySubrole(.floatingWindow)
        hudPanel.setAccessibilityLabel("\(CorridorIdentity.displayName) approval request for \(self.ticketAction)")
        hudPanel.isFloatingPanel = true
        hudPanel.level = .screenSaver
        hudPanel.sharingType = .none
        hudPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hudPanel.hidesOnDeactivate = false
        hudPanel.becomesKeyOnlyIfNeeded = true
        hudPanel.isReleasedWhenClosed = false
        hudPanel.defaultButtonCell = nil
        hudPanel.standardWindowButton(.closeButton)?.isHidden = true
        hudPanel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        hudPanel.standardWindowButton(.zoomButton)?.isHidden = true
        self.panel = hudPanel

        super.init()
        configureContent(ticket: ticket, operatorLabel: operatorLabel)
    }

    func present() {
        if let visibleFrame = NSScreen.main?.visibleFrame {
            let originX = visibleFrame.midX - (panel.frame.width / 2.0)
            let originY = visibleFrame.maxY - panel.frame.height - 48.0
            panel.setFrameOrigin(NSPoint(x: originX, y: originY))
        } else {
            panel.center()
        }

        approveButton.isEnabled = false
        panel.orderFrontRegardless()
        presentedAt = ProcessInfo.processInfo.systemUptime

        let announcement = "\(CorridorIdentity.displayName) approval requested for \(ticketAction). Press Escape to reject or click Approve with a physical pointer."
        NSAccessibility.post(
            element: panel,
            notification: .announcementRequested,
            userInfo: [
                .announcement: announcement,
                .priority: NSAccessibilityPriorityLevel.high.rawValue
            ]
        )

        let delay = ApprovalHUDGate.minimumArmingDelaySeconds
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, !self.hasResolved else { return }
            self.approveButton.isEnabled = true
            self.statusLabel.stringValue = "Verify target digest and click Approve with a physical pointer (or press Escape to reject)."
        }
    }

    func dismissSilently() {
        guard !hasResolved else { return }
        hasResolved = true
        panel.orderOut(nil)
        panel.close()
    }

    private func configureContent(ticket: ApprovalTicket, operatorLabel: String?) {
        let rootStack = NSStackView()
        rootStack.orientation = .vertical
        rootStack.alignment = .leading
        rootStack.spacing = 8
        rootStack.edgeInsets = NSEdgeInsets(top: 16, left: 18, bottom: 16, right: 18)
        rootStack.translatesAutoresizingMaskIntoConstraints = false

        let headerLabel = NSTextField(labelWithString: "\(CorridorIdentity.displayName) Approval Request")
        headerLabel.font = NSFont.boldSystemFont(ofSize: 15)
        rootStack.addArrangedSubview(headerLabel)

        let resolvedOperator = Self.normalizedText(operatorLabel, fallback: "Local Operator")
        let resolvedAction = Self.normalizedText(ticket.action, fallback: "unknown")
        let resolvedRole = Self.normalizedText(ticket.locator.role, fallback: "unknown")
        let resolvedRef = Self.normalizedText(ticket.refId, fallback: ticket.locator.refId)
        let digestPrefix = Self.prefixDigest(ticket.targetDigest)

        rootStack.addArrangedSubview(Self.makeDetailRow(label: "Operator:", value: resolvedOperator, monospaced: false))
        rootStack.addArrangedSubview(Self.makeDetailRow(label: "Action:", value: resolvedAction, monospaced: true))
        rootStack.addArrangedSubview(Self.makeDetailRow(label: "Role:", value: resolvedRole, monospaced: true))
        rootStack.addArrangedSubview(Self.makeDetailRow(label: "Ref ID:", value: resolvedRef, monospaced: true))
        rootStack.addArrangedSubview(Self.makeDetailRow(label: "Target Digest:", value: digestPrefix, monospaced: true))

        statusLabel.font = NSFont.systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.maximumNumberOfLines = 2
        rootStack.addArrangedSubview(statusLabel)

        let rejectButton = NSButton(title: "Reject", target: self, action: #selector(handleReject(_:)))
        rejectButton.bezelStyle = .rounded
        rejectButton.keyEquivalent = "\u{1b}"
        rejectButton.setAccessibilityLabel("Reject \(resolvedAction)")

        approveButton.target = self
        approveButton.action = #selector(handleApprove(_:))
        approveButton.bezelStyle = .rounded
        approveButton.keyEquivalent = ""
        approveButton.refusesFirstResponder = true
        approveButton.setAccessibilityLabel("Approve \(resolvedAction)")

        let buttonRow = NSStackView(views: [NSView(), rejectButton, approveButton])
        buttonRow.orientation = .horizontal
        buttonRow.spacing = 10
        rootStack.addArrangedSubview(buttonRow)

        let container = NSView(frame: panel.frame)
        if NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast {
            container.wantsLayer = true
            container.layer?.borderWidth = 1.5
            container.layer?.borderColor = NSColor.labelColor.cgColor
        }
        container.addSubview(rootStack)
        NSLayoutConstraint.activate([
            rootStack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            rootStack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            rootStack.topAnchor.constraint(equalTo: container.topAnchor),
            rootStack.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            buttonRow.widthAnchor.constraint(equalTo: rootStack.widthAnchor, constant: -36)
        ])
        panel.contentView = container
    }

    @objc private func handleApprove(_ sender: NSButton) {
        guard !hasResolved else { return }

        let currentEvent = NSApp?.currentEvent
        let isKeyboardTrigger: Bool
        if let event = currentEvent {
            isKeyboardTrigger = (event.type == .keyDown || event.type == .keyUp || event.type == .flagsChanged)
        } else {
            isKeyboardTrigger = false
        }

        let isPhysicalHIDSource: Bool
        if let event = currentEvent, event.type == .leftMouseUp || event.type == .leftMouseDown {
            if let cgEvent = event.cgEvent {
                let rawState = cgEvent.getIntegerValueField(.eventSourceStateID)
                isPhysicalHIDSource = (rawState == Int64(CGEventSourceStateID.hidSystemState.rawValue))
            } else {
                isPhysicalHIDSource = false
            }
        } else {
            isPhysicalHIDSource = false
        }

        let eventTimestamp = currentEvent?.timestamp ?? presentedAt
        let gateVerdict = ApprovalHUDGate.shouldAcceptApprovalInput(
            presentedAt: presentedAt,
            eventTimestamp: eventTimestamp,
            isKeyboardTrigger: isKeyboardTrigger,
            isPhysicalHIDSource: isPhysicalHIDSource
        )

        guard gateVerdict.accepted else {
            statusLabel.textColor = .systemRed
            statusLabel.stringValue = gateVerdict.rejectionReason ?? "Approval input rejected."
            NSSound.beep()
            return
        }

        completeDecision(approved: true, reason: nil)
    }

    @objc private func handleReject(_ sender: NSButton) {
        guard !hasResolved else { return }
        completeDecision(approved: false, reason: "Rejected by operator on approval HUD.")
    }

    private func completeDecision(approved: Bool, reason: String?) {
        hasResolved = true
        controller?.sessionDidResolve(ticketId: ticketId)
        panel.orderOut(nil)
        panel.close()
        decisionHandler(approved, "hud_operator", reason)
    }

    private static func makeDetailRow(label: String, value: String, monospaced: Bool) -> NSStackView {
        let keyField = NSTextField(labelWithString: label)
        keyField.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        keyField.alignment = .right
        keyField.translatesAutoresizingMaskIntoConstraints = false
        keyField.widthAnchor.constraint(equalToConstant: 104).isActive = true

        let valueField = NSTextField(labelWithString: value)
        valueField.font = monospaced
            ? NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
            : NSFont.systemFont(ofSize: 12)
        valueField.lineBreakMode = .byTruncatingTail

        let row = NSStackView(views: [keyField, valueField])
        row.orientation = .horizontal
        row.spacing = 8
        return row
    }

    private static func normalizedText(_ raw: String?, fallback: String) -> String {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return fallback
        }
        return trimmed
    }

    private static func prefixDigest(_ digest: String?) -> String {
        guard let digest, !digest.isEmpty else { return "—" }
        return String(digest.prefix(12))
    }
}
#endif
