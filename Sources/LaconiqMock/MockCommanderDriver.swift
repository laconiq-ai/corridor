import Foundation
import LaconiqCore

public final class MockCommanderDriver: CommanderDriverProtocol, @unchecked Sendable {
    private static let onePixelPNGBase64 =
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="

    private let lock = NSLock()
    public var screenRecordingAuthorized: Bool = true
    public var secureEventInputActive: Bool = false
    public var simulatedSensitiveWindow: Bool = false
    public var simulatedConcealedClipboard: Bool = false
    public var clipboardText: String = ""
    public var knownWindowIds: Set<String>? = nil
    public var knownDisplayIds: Set<UInt32>? = nil

    public init() {}

    public func isScreenRecordingAuthorized() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return screenRecordingAuthorized
    }

    public func isSecureEventInputActive() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return secureEventInputActive
    }

    public func captureScreenshot(request: ScreenshotCaptureRequest) throws -> ScreenshotArtifact {
        lock.lock()
        let secure = secureEventInputActive
        let sensitive = simulatedSensitiveWindow
        let authorized = screenRecordingAuthorized
        let allowedWindows = knownWindowIds
        let allowedDisplays = knownDisplayIds
        lock.unlock()

        if secure || sensitive {
            throw CommanderError.screenshotSensitiveWindow()
        }

        let targetId: String
        switch request.scope {
        case .window:
            let rawWin = (request.windowId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawWin.isEmpty else {
                throw ServiceError.windowNotFound(windowId: "")
            }
            if let allowedWindows, !allowedWindows.contains(rawWin) {
                throw ServiceError.windowNotFound(windowId: rawWin)
            }
            targetId = rawWin
        case .display:
            if let explicitDisp = request.displayId {
                guard explicitDisp > 0 else {
                    throw ServiceError.invalidParameter(parameter: "display_id", reason: "DISPLAY_NOT_FOUND: Display '\(explicitDisp)' was not found.")
                }
                if let allowedDisplays, !allowedDisplays.contains(explicitDisp) {
                    throw ServiceError.invalidParameter(parameter: "display_id", reason: "DISPLAY_NOT_FOUND: Display '\(explicitDisp)' was not found.")
                }
                targetId = String(explicitDisp)
            } else {
                if let allowedDisplays, allowedDisplays.isEmpty {
                    throw ServiceError.invalidParameter(parameter: "display_id", reason: "DISPLAY_NOT_FOUND: Main display unavailable.")
                }
                targetId = String(allowedDisplays?.sorted().first ?? 1)
            }
        }

        guard authorized else {
            throw CommanderError.screenRecordingDenied()
        }

        let bytes = Data(base64Encoded: Self.onePixelPNGBase64)?.count ?? 68
        return ScreenshotArtifact(
            pngBase64: Self.onePixelPNGBase64,
            width: 1,
            height: 1,
            byteCount: bytes,
            sha256: DigestEngine.sha256(Self.onePixelPNGBase64),
            scope: request.scope,
            targetId: targetId
        )
    }

    public func readClipboardPlainText() throws -> String {
        lock.lock()
        let concealed = simulatedConcealedClipboard
        let current = clipboardText
        lock.unlock()
        if concealed {
            throw CommanderError.clipboardConcealedData()
        }
        if current.utf8.count > 65_536 {
            throw CommanderError.resourceCapExceeded("Clipboard plain-text payload exceeds 64 KiB limit.")
        }
        return current
    }

    public func writeClipboardPlainText(_ text: String) throws {
        if text.utf8.count > 65_536 {
            throw CommanderError.resourceCapExceeded("Clipboard plain-text payload exceeds 64 KiB limit.")
        }
        lock.lock()
        clipboardText = text
        lock.unlock()
    }
}
