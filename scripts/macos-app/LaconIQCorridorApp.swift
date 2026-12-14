import AppKit
import ApplicationServices
import Darwin
import Foundation

// MARK: - Core Setup, App Accessibility Broker & Client Configurator Engine

enum CorridorSetupEngine {
    static let appDisplayName = "LaconIQ Corridor"
    static let bundleIdentifier = "com.laconiq.corridor"
    static let targetVersion = "1.3.1"
    static let serverKey = "laconiq-corridor"

    enum AIClient: String, CaseIterable {
        case claudeDesktop = "claude"
        case claudeCode = "claude-code"
        case cursor = "cursor"
        case codex = "codex"
        case geminiCLI = "gemini"
        case antigravity = "antigravity"

        var displayName: String {
            switch self {
            case .claudeDesktop: return "Claude Desktop"
            case .claudeCode: return "Claude Code"
            case .cursor: return "Cursor"
            case .codex: return "OpenAI Codex"
            case .geminiCLI: return "Gemini"
            case .antigravity: return "Antigravity"
            }
        }

        var subtitlePath: String {
            switch self {
            case .claudeDesktop: return "~/Library/Application Support/Claude/claude_desktop_config.json"
            case .claudeCode: return "~/.claude.json"
            case .cursor: return "~/.cursor/mcp.json"
            case .codex: return "~/.codex/config.toml"
            case .geminiCLI: return "~/.gemini/settings.json"
            case .antigravity: return "~/.gemini/antigravity/mcp_config.json"
            }
        }

        func configURL(homeDir: URL) -> URL {
            switch self {
            case .claudeDesktop: return homeDir.appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json")
            case .claudeCode: return homeDir.appendingPathComponent(".claude.json")
            case .cursor: return homeDir.appendingPathComponent(".cursor/mcp.json")
            case .codex: return homeDir.appendingPathComponent(".codex/config.toml")
            case .geminiCLI: return homeDir.appendingPathComponent(".gemini/settings.json")
            case .antigravity: return homeDir.appendingPathComponent(".gemini/antigravity/mcp_config.json")
            }
        }

        func isDetected(homeDir: URL = CorridorSetupEngine.homeDirectory, allowSystemApps: Bool = true) -> Bool {
            let fm = FileManager.default
            if fm.fileExists(atPath: configURL(homeDir: homeDir).path) { return true }
            switch self {
            case .claudeDesktop:
                return fm.fileExists(atPath: homeDir.appendingPathComponent("Library/Application Support/Claude").path)
                    || (allowSystemApps && fm.fileExists(atPath: "/Applications/Claude.app"))
            case .claudeCode:
                return fm.fileExists(atPath: homeDir.appendingPathComponent(".claude").path)
            case .cursor:
                return fm.fileExists(atPath: homeDir.appendingPathComponent(".cursor").path)
                    || (allowSystemApps && fm.fileExists(atPath: "/Applications/Cursor.app"))
            case .codex:
                return fm.fileExists(atPath: homeDir.appendingPathComponent(".codex").path)
            case .geminiCLI:
                return fm.fileExists(atPath: homeDir.appendingPathComponent(".gemini").path)
            case .antigravity:
                return fm.fileExists(atPath: homeDir.appendingPathComponent(".gemini/antigravity").path)
            }
        }
    }

    static var homeDirectory: URL {
        if let envHome = ProcessInfo.processInfo.environment["HOME"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !envHome.isEmpty {
            return URL(fileURLWithPath: envHome, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    static var localBinDirectory: URL { homeDirectory.appendingPathComponent(".local/bin", isDirectory: true) }
    static var localShareWebDirectory: URL { homeDirectory.appendingPathComponent(".local/share/corridor-web", isDirectory: true) }
    static var installedBinaryURL: URL { localBinDirectory.appendingPathComponent("laconiq-corridor", isDirectory: false) }
    static var installedSymlinkURL: URL { localBinDirectory.appendingPathComponent("corridor", isDirectory: false) }

    static func bundledResourcesDir() -> URL {
        if let resURL = Bundle.main.resourceURL, FileManager.default.fileExists(atPath: resURL.path) {
            return resURL
        }
        let execURL = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        return execURL.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources", isDirectory: true)
    }

    static func bundledBinaryURL() -> URL { bundledResourcesDir().appendingPathComponent("bin/laconiq-corridor") }
    static func bundledSymlinkURL() -> URL { bundledResourcesDir().appendingPathComponent("bin/corridor") }
    static func bundledWebDirURL() -> URL { bundledResourcesDir().appendingPathComponent("corridor-web", isDirectory: true) }

    static func queryInstalledCLIVersion() -> String? {
        let target = installedBinaryURL
        guard FileManager.default.isExecutableFile(atPath: target.path) else { return nil }
        let proc = Process()
        proc.executableURL = target
        proc.arguments = ["version"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0,
                  let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let payload = obj["data"] as? [String: Any],
                  let ver = payload["version"] as? String else { return nil }
            return ver.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch { return nil }
    }

    static func installOrUpdateCLI() throws -> String {
        let src = bundledBinaryURL()
        guard FileManager.default.isExecutableFile(atPath: src.path) else {
            throw NSError(domain: bundleIdentifier, code: 1, userInfo: [NSLocalizedDescriptionKey: "Bundled binary missing inside app Resources/bin/laconiq-corridor."])
        }
        let fm = FileManager.default
        try fm.createDirectory(at: localBinDirectory, withIntermediateDirectories: true)
        let tempDest = localBinDirectory.appendingPathComponent(".laconiq-corridor.tmp.\(UUID().uuidString)")
        try fm.copyItem(at: src, to: tempDest)
        _ = chmod(tempDest.path, mode_t(0o755))

        let finalBin = installedBinaryURL
        if fm.fileExists(atPath: finalBin.path) {
            _ = try fm.replaceItemAt(finalBin, withItemAt: tempDest)
        } else {
            try fm.moveItem(at: tempDest, to: finalBin)
        }
        _ = chmod(finalBin.path, mode_t(0o755))

        var st = stat()
        if lstat(installedSymlinkURL.path, &st) == 0 { _ = unlink(installedSymlinkURL.path) }
        _ = symlink("laconiq-corridor", installedSymlinkURL.path)

        let bundledWeb = bundledWebDirURL()
        if fm.fileExists(atPath: bundledWeb.appendingPathComponent("local_server.py").path) {
            try fm.createDirectory(at: localShareWebDirectory.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: localShareWebDirectory.path) { try? fm.removeItem(at: localShareWebDirectory) }
            try fm.copyItem(at: bundledWeb, to: localShareWebDirectory)
        }

        ensureLocalBinInShellProfile()
        return queryInstalledCLIVersion() ?? targetVersion
    }

    private static func ensureLocalBinInShellProfile() {
        let zprofile = homeDirectory.appendingPathComponent(".zprofile")
        let existing = (try? String(contentsOf: zprofile, encoding: .utf8)) ?? ""
        guard !existing.contains(".local/bin") else { return }
        let addition = (existing.isEmpty || existing.hasSuffix("\n") ? "" : "\n")
            + "# Added by LaconIQ Corridor Setup\nexport PATH=\"$HOME/.local/bin:$PATH\"\n"
        try? (existing + addition).write(to: zprofile, atomically: true, encoding: .utf8)
    }

    static func preferredMCPCommandPath() -> String {
        FileManager.default.isExecutableFile(atPath: installedBinaryURL.path) ? installedBinaryURL.path : bundledBinaryURL().path
    }

    static func isClientConfigured(_ client: AIClient, homeDir: URL = homeDirectory) -> Bool {
        let url = client.configURL(homeDir: homeDir)
        guard FileManager.default.fileExists(atPath: url.path), let data = try? Data(contentsOf: url) else { return false }
        switch client {
        case .claudeDesktop, .claudeCode, .cursor, .geminiCLI, .antigravity:
            guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let servers = root["mcpServers"] as? [String: Any],
                  let entry = servers[serverKey] as? [String: Any],
                  let cmd = entry["command"] as? String, !cmd.isEmpty else { return false }
            return true
        case .codex:
            guard let text = String(data: data, encoding: .utf8) else { return false }
            return text.contains("[mcp_servers.\"\(serverKey)\"]") || text.contains("[mcp_servers.\(serverKey)]")
        }
    }

    /// Outcome of one `laconiq-corridor setup-agents` run: clients written, and clients the CLI left
    /// untouched with its skip code (for example ERR_CONFIG_SYMLINK_SKIPPED or ERR_CONFIG_PARSE_FAILED).
    struct SetupResult {
        var configured: [String] = []
        var skipped: [(client: String, displayName: String, code: String, reason: String)] = []
    }

    /// The app has no config-writing code of its own: it runs `setup-agents` from the given CLI, so the
    /// CLI's symlink, parse, backup and per-client skip guards apply. Callers pass the CLI explicitly:
    /// the buttons use only the app's own bundled CLI (`appConfigure`), never one found via PATH or HOME.
    static func configureClients(_ clients: [AIClient], homeDir: URL = homeDirectory, commandPath: String? = nil, cliPath cli: URL) throws -> SetupResult {
        guard !clients.isEmpty else { return SetupResult() } // setup-agents with no --client means all clients
        guard FileManager.default.isExecutableFile(atPath: cli.path) else {
            throw NSError(domain: bundleIdentifier, code: 3, userInfo: [NSLocalizedDescriptionKey: "The laconiq-corridor command-line tool was not found at \(cli.path). Nothing was configured."])
        }
        var args = ["setup-agents", "--home", homeDir.path, "--command-path", commandPath ?? preferredMCPCommandPath(), "--use-grants"]
        for client in clients { args += ["--client", client.rawValue] }
        let proc = Process()
        proc.executableURL = cli
        proc.arguments = args
        let outPipe = Pipe(), errPipe = Pipe()
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        try proc.run()
        var errData = Data()
        let errDone = DispatchSemaphore(value: 0)
        DispatchQueue.global().async { errData = errPipe.fileHandleForReading.readDataToEndOfFile(); errDone.signal() }
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        errDone.wait()
        guard proc.terminationStatus == 0,
              let obj = try? JSONSerialization.jsonObject(with: outData) as? [String: Any],
              obj["ok"] as? Bool == true else {
            let detail = (try? JSONSerialization.jsonObject(with: errData) as? [String: Any])?["message"] as? String
                ?? String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw NSError(domain: bundleIdentifier, code: 4, userInfo: [NSLocalizedDescriptionKey: "setup-agents failed (exit \(proc.terminationStatus)): \(detail)"])
        }
        var result = SetupResult()
        for rec in (obj["clients"] as? [[String: Any]]) ?? [] {
            if let name = rec["client"] as? String { result.configured.append(name) }
        }
        for rec in (obj["skippedClients"] as? [[String: Any]]) ?? [] {
            result.skipped.append((rec["client"] as? String ?? "", rec["displayName"] as? String ?? "",
                                   rec["code"] as? String ?? "", rec["reason"] as? String ?? ""))
        }
        return result
    }

    /// What Configure and Connect Detected Apps run. Uses ONLY the CLI inside this app's own
    /// Resources (from Bundle.main); if it is missing, or installing/updating the user's CLI fails,
    /// it throws before any client config is touched.
    static func appConfigure(_ clients: [AIClient], homeDir: URL = homeDirectory, commandPath: String? = nil) throws -> SetupResult {
        guard !clients.isEmpty else { return SetupResult() }
        let bundled = bundledBinaryURL()
        guard FileManager.default.isExecutableFile(atPath: bundled.path) else {
            throw NSError(domain: bundleIdentifier, code: 5, userInfo: [NSLocalizedDescriptionKey: "The command-line tool bundled with this app is missing or not executable at \(bundled.path). Reinstall LaconIQ Corridor. Nothing was configured."])
        }
        if queryInstalledCLIVersion() != targetVersion {
            do {
                _ = try installOrUpdateCLI()
            } catch {
                throw NSError(domain: bundleIdentifier, code: 6, userInfo: [NSLocalizedDescriptionKey: "Installing the command-line tool failed: \(error.localizedDescription). Nothing was configured."])
            }
        }
        return try configureClients(clients, homeDir: homeDir, commandPath: commandPath ?? preferredMCPCommandPath(), cliPath: bundled)
    }

    /// One footer line for a setup result: what was configured, and each skipped client with its code.
    static func describe(_ result: SetupResult) -> (message: String, isError: Bool) {
        let names = result.configured.compactMap { AIClient(rawValue: $0)?.displayName }
        var parts: [String] = []
        if !names.isEmpty { parts.append("Configured \(names.joined(separator: ", ")). Restart those apps to load Corridor.") }
        if !result.skipped.isEmpty {
            let skips = result.skipped.map { "\($0.displayName.isEmpty ? $0.client : $0.displayName) (\($0.code): \($0.reason))" }
            parts.append("Skipped, file left unchanged: \(skips.joined(separator: "; "))")
        }
        return (parts.isEmpty ? "Nothing to configure." : parts.joined(separator: " "), !result.skipped.isEmpty)
    }

    static func isAccessibilityTrusted(prompt: Bool = false) -> Bool {
        if prompt {
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        }
        return AXIsProcessTrusted()
    }

    static func openAccessibilitySettings() {
        _ = isAccessibilityTrusted(prompt: true)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static func startAppBrokerProcess() -> Process? {
        let bin = bundledBinaryURL()
        guard FileManager.default.isExecutableFile(atPath: bin.path) else { return nil }
        let proc = Process()
        proc.executableURL = bin
        proc.arguments = ["--local-app-broker-daemon", "--approval-hud"]
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        return (try? proc.run()) != nil ? proc : nil
    }

    static func launchDashboardAndOpenBrowser(port: Int = 8788) throws -> String {
        let bin = FileManager.default.isExecutableFile(atPath: installedBinaryURL.path) ? installedBinaryURL : bundledBinaryURL()
        let proc = Process()
        proc.executableURL = bin
        proc.arguments = ["up", "--port", String(port)]
        var env = ProcessInfo.processInfo.environment
        if FileManager.default.fileExists(atPath: bundledWebDirURL().appendingPathComponent("local_server.py").path) {
            env["CORRIDOR_WEB_ROOT"] = bundledWebDirURL().path
        }
        proc.environment = env
        let out = Pipe()
        proc.standardOutput = out
        proc.standardError = out
        try proc.run()
        proc.waitUntilExit()
        let dashURL = "ht" + "tp://127.0.0.1:\(port)/dashboard"
        if proc.terminationStatus == 0, let url = URL(string: dashURL) {
            NSWorkspace.shared.open(url)
        }
        return dashURL
    }
}

// MARK: - AppKit Novice Setup & App-Anchored Accessibility Broker Controller

final class CorridorSetupAppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?
    private var cliStatusField: NSTextField!
    private var axStatusField: NSTextField!
    private var dashStatusField: NSTextField!
    private var footerField: NSTextField!
    private var clientStatusFields: [CorridorSetupEngine.AIClient: NSTextField] = [:]
    private var refreshTimer: Timer?
    private var brokerProcess: Process?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        brokerProcess = CorridorSetupEngine.startAppBrokerProcess()
        buildAndShowWindow()
        refreshAllStatuses()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.refreshAllStatuses()
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let proc = brokerProcess, proc.isRunning { proc.terminate() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private func setupMainMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About \(CorridorSetupEngine.appDisplayName)", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Quit \(CorridorSetupEngine.appDisplayName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        NSApp.mainMenu = mainMenu
    }

    private func buildAndShowWindow() {
        let rect = NSRect(x: 0, y: 0, width: 660, height: 670)
        let win = NSWindow(contentRect: rect, styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        win.title = "\(CorridorSetupEngine.appDisplayName) \(CorridorSetupEngine.targetVersion) - Setup & Broker"
        win.isReleasedWhenClosed = false

        let rootStack = NSStackView()
        rootStack.orientation = .vertical
        rootStack.alignment = .leading
        rootStack.spacing = 14
        rootStack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 18, right: 24)
        rootStack.translatesAutoresizingMaskIntoConstraints = false

        let headerRow = NSStackView()
        headerRow.orientation = .horizontal
        headerRow.alignment = .centerY
        headerRow.spacing = 14
        let iconView = NSImageView()
        iconView.image = NSApp.applicationIconImage
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([iconView.widthAnchor.constraint(equalToConstant: 48), iconView.heightAnchor.constraint(equalToConstant: 48)])

        let titleStack = NSStackView()
        titleStack.orientation = .vertical
        titleStack.alignment = .leading
        titleStack.spacing = 2
        let titleLabel = NSTextField(labelWithString: "\(CorridorSetupEngine.appDisplayName) \(CorridorSetupEngine.targetVersion)")
        titleLabel.font = NSFont.systemFont(ofSize: 19, weight: .bold)
        let subtitleLabel = NSTextField(labelWithString: "Standalone App Accessibility Broker & Zero-Config Permissions Hub")
        subtitleLabel.font = NSFont.systemFont(ofSize: 12.5)
        subtitleLabel.textColor = .secondaryLabelColor
        titleStack.addArrangedSubview(titleLabel)
        titleStack.addArrangedSubview(subtitleLabel)
        headerRow.addArrangedSubview(iconView)
        headerRow.addArrangedSubview(titleStack)
        rootStack.addArrangedSubview(headerRow)

        cliStatusField = makeBadgeLabel()
        let cliCard = makeSectionCard(
            stepTitle: "1. Install CLI & Web Dashboard (~/.local/bin/corridor)",
            detail: "Installs universal laconiq-corridor v\(CorridorSetupEngine.targetVersion) and bundled Permissions Dashboard assets.",
            statusField: cliStatusField,
            button: makeActionButton(title: "Install / Update CLI", action: #selector(handleInstallCLI))
        )
        rootStack.addArrangedSubview(cliCard)
        cliCard.widthAnchor.constraint(equalTo: rootStack.widthAnchor, constant: -48).isActive = true

        axStatusField = makeBadgeLabel()
        let axCard = makeSectionCard(
            stepTitle: "2. Grant Accessibility to LaconIQ Corridor.app Only",
            detail: "Keep this app open so AI clients broker through com.laconiq.corridor without granting terminal Accessibility.",
            statusField: axStatusField,
            button: makeActionButton(title: "Open / Check Accessibility", action: #selector(handleOpenAccessibility))
        )
        rootStack.addArrangedSubview(axCard)
        axCard.widthAnchor.constraint(equalTo: rootStack.widthAnchor, constant: -48).isActive = true

        dashStatusField = makeBadgeLabel()
        dashStatusField.stringValue = "127.0.0.1:8788"
        dashStatusField.textColor = .secondaryLabelColor
        let dashCard = makeSectionCard(
            stepTitle: "3. Open Unified Permissions Dashboard (Calm v5)",
            detail: "Runs corridor up, seals a 24h workspace grant, and opens your local Permissions Dashboard.",
            statusField: dashStatusField,
            button: makeActionButton(title: "Open Dashboard", action: #selector(handleOpenDashboard))
        )
        rootStack.addArrangedSubview(dashCard)
        dashCard.widthAnchor.constraint(equalTo: rootStack.widthAnchor, constant: -48).isActive = true

        let clientsBox = NSBox()
        clientsBox.boxType = .custom
        clientsBox.cornerRadius = 10
        clientsBox.borderWidth = 1
        clientsBox.borderColor = NSColor.separatorColor
        clientsBox.fillColor = NSColor.controlBackgroundColor
        clientsBox.contentViewMargins = NSSize(width: 16, height: 12)

        let clientsStack = NSStackView()
        clientsStack.orientation = .vertical
        clientsStack.alignment = .leading
        clientsStack.spacing = 8
        clientsStack.translatesAutoresizingMaskIntoConstraints = false

        let clientsTopRow = NSStackView()
        clientsTopRow.orientation = .horizontal
        clientsTopRow.alignment = .centerY
        let clientsHeader = NSTextField(labelWithString: "4. Connect Installed Desktop AI Apps")
        clientsHeader.font = NSFont.systemFont(ofSize: 13.5, weight: .semibold)
        let configAllBtn = makeActionButton(title: "Connect Detected Apps", action: #selector(handleConfigureDetected))
        configAllBtn.bezelColor = .controlAccentColor
        let spacerTop = NSView()
        spacerTop.setContentHuggingPriority(.defaultLow, for: .horizontal)
        clientsTopRow.addArrangedSubview(clientsHeader)
        clientsTopRow.addArrangedSubview(spacerTop)
        clientsTopRow.addArrangedSubview(configAllBtn)
        clientsStack.addArrangedSubview(clientsTopRow)
        clientsTopRow.widthAnchor.constraint(equalTo: clientsStack.widthAnchor).isActive = true

        for (index, client) in CorridorSetupEngine.AIClient.allCases.enumerated() {
            let row = NSStackView()
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 10
            let infoStack = NSStackView()
            infoStack.orientation = .vertical
            infoStack.alignment = .leading
            infoStack.spacing = 1
            let nameLabel = NSTextField(labelWithString: client.displayName)
            nameLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
            let pathLabel = NSTextField(labelWithString: client.subtitlePath)
            pathLabel.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .regular)
            pathLabel.textColor = .secondaryLabelColor
            infoStack.addArrangedSubview(nameLabel)
            infoStack.addArrangedSubview(pathLabel)

            let statusLbl = makeBadgeLabel()
            clientStatusFields[client] = statusLbl
            let btn = makeActionButton(title: "Configure", action: #selector(handleConfigureSingle(_:)))
            btn.tag = index
            let rowSpacer = NSView()
            rowSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
            row.addArrangedSubview(infoStack)
            row.addArrangedSubview(rowSpacer)
            row.addArrangedSubview(statusLbl)
            row.addArrangedSubview(btn)
            clientsStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: clientsStack.widthAnchor).isActive = true
        }

        clientsBox.contentView = clientsStack
        rootStack.addArrangedSubview(clientsBox)
        clientsBox.widthAnchor.constraint(equalTo: rootStack.widthAnchor, constant: -48).isActive = true

        footerField = NSTextField(labelWithString: "App Accessibility Broker active. Grant Accessibility to LaconIQ Corridor, then connect your AI apps.")
        footerField.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        footerField.textColor = .secondaryLabelColor
        footerField.lineBreakMode = .byTruncatingTail
        rootStack.addArrangedSubview(footerField)

        let container = NSView(frame: rect)
        container.addSubview(rootStack)
        NSLayoutConstraint.activate([
            rootStack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            rootStack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            rootStack.topAnchor.constraint(equalTo: container.topAnchor),
            rootStack.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor)
        ])
        win.contentView = container
        win.center()
        win.makeKeyAndOrderFront(nil)
        self.window = win
    }

    private func makeSectionCard(stepTitle: String, detail: String, statusField: NSTextField, button: NSButton) -> NSBox {
        let box = NSBox()
        box.boxType = .custom
        box.cornerRadius = 10
        box.borderWidth = 1
        box.borderColor = NSColor.separatorColor
        box.fillColor = NSColor.controlBackgroundColor
        box.contentViewMargins = NSSize(width: 16, height: 10)
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        let leftStack = NSStackView()
        leftStack.orientation = .vertical
        leftStack.alignment = .leading
        leftStack.spacing = 2
        let heading = NSTextField(labelWithString: stepTitle)
        heading.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        let desc = NSTextField(wrappingLabelWithString: detail)
        desc.font = NSFont.systemFont(ofSize: 11)
        desc.textColor = .secondaryLabelColor
        desc.maximumNumberOfLines = 2
        leftStack.addArrangedSubview(heading)
        leftStack.addArrangedSubview(desc)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        row.addArrangedSubview(leftStack)
        row.addArrangedSubview(spacer)
        row.addArrangedSubview(statusField)
        row.addArrangedSubview(button)
        box.contentView = row
        return box
    }

    private func makeBadgeLabel() -> NSTextField {
        let tf = NSTextField(labelWithString: "Checking...")
        tf.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        tf.alignment = .right
        return tf
    }

    private func makeActionButton(title: String, action: Selector) -> NSButton {
        let btn = NSButton(title: title, target: self, action: action)
        btn.bezelStyle = .rounded
        btn.controlSize = .regular
        return btn
    }

    @objc private func handleInstallCLI() {
        do {
            let installedVer = try CorridorSetupEngine.installOrUpdateCLI()
            setFooter("Installed ~/.local/bin/corridor (v\(installedVer)) and ~/.local/share/corridor-web.", isError: false)
            refreshAllStatuses()
        } catch {
            setFooter("CLI install failed: \(error.localizedDescription)", isError: true)
        }
    }

    @objc private func handleOpenAccessibility() {
        CorridorSetupEngine.openAccessibilitySettings()
        refreshAllStatuses()
        if CorridorSetupEngine.isAccessibilityTrusted() {
            setFooter("macOS Accessibility permission is granted to LaconIQ Corridor.app.", isError: false)
        } else {
            setFooter("Opened System Settings -> Privacy & Security -> Accessibility. Toggle on LaconIQ Corridor.", isError: false)
        }
    }

    @objc private func handleOpenDashboard() {
        do {
            let url = try CorridorSetupEngine.launchDashboardAndOpenBrowser()
            dashStatusField.stringValue = "Running"
            dashStatusField.textColor = .systemGreen
            setFooter("Launched Permissions Dashboard at \(url).", isError: false)
            refreshAllStatuses()
        } catch {
            setFooter("Dashboard launch failed: \(error.localizedDescription)", isError: true)
        }
    }

    @objc private func handleConfigureSingle(_ sender: NSButton) {
        let all = CorridorSetupEngine.AIClient.allCases
        guard sender.tag >= 0 && sender.tag < all.count else { return }
        runConfigure([all[sender.tag]])
    }

    @objc private func handleConfigureDetected() {
        let detected = CorridorSetupEngine.AIClient.allCases.filter { $0.isDetected() }
        if detected.isEmpty {
            setFooter("No installed desktop AI apps detected yet; use Configure beside a specific client to pre-create its file.", isError: false)
            return
        }
        runConfigure(detected)
    }

    /// Both buttons use the CLI's `setup-agents`; skipped clients are listed with their codes.
    private func runConfigure(_ clients: [CorridorSetupEngine.AIClient]) {
        do {
            let summary = CorridorSetupEngine.describe(try CorridorSetupEngine.appConfigure(clients))
            setFooter(summary.message, isError: summary.isError)
        } catch {
            setFooter("Configuration failed: \(error.localizedDescription)", isError: true)
        }
        refreshAllStatuses()
    }

    private func refreshAllStatuses() {
        if let ver = CorridorSetupEngine.queryInstalledCLIVersion() {
            if ver == CorridorSetupEngine.targetVersion {
                cliStatusField.stringValue = "Installed v\(ver)"
                cliStatusField.textColor = .systemGreen
            } else {
                cliStatusField.stringValue = "Update (\(ver) -> \(CorridorSetupEngine.targetVersion))"
                cliStatusField.textColor = .systemOrange
            }
        } else {
            cliStatusField.stringValue = "Not Installed"
            cliStatusField.textColor = .secondaryLabelColor
        }

        let brokerAlive = brokerProcess?.isRunning == true
        if CorridorSetupEngine.isAccessibilityTrusted() {
            axStatusField.stringValue = brokerAlive ? "Granted · Broker Live" : "Granted"
            axStatusField.textColor = .systemGreen
        } else {
            axStatusField.stringValue = "Grant to App"
            axStatusField.textColor = .systemOrange
        }

        for client in CorridorSetupEngine.AIClient.allCases {
            guard let field = clientStatusFields[client] else { continue }
            if CorridorSetupEngine.isClientConfigured(client) {
                field.stringValue = "Configured"
                field.textColor = .systemGreen
            } else if client.isDetected() {
                field.stringValue = "Detected"
                field.textColor = .systemBlue
            } else {
                field.stringValue = "Not Installed"
                field.textColor = .secondaryLabelColor
            }
        }
    }

    private func setFooter(_ message: String, isError: Bool) {
        footerField.stringValue = message
        footerField.textColor = isError ? .systemRed : .labelColor
    }
}

// MARK: - Entry Point (GUI + Headless Self-Test / Configurator Mode)

let cliArgs = CommandLine.arguments

if cliArgs.contains("--self-test") {
    let binExists = FileManager.default.isExecutableFile(atPath: CorridorSetupEngine.bundledBinaryURL().path)
    var linkPointsToCorridor = false
    if let dest = try? FileManager.default.destinationOfSymbolicLink(atPath: CorridorSetupEngine.bundledSymlinkURL().path) {
        linkPointsToCorridor = (dest == "laconiq-corridor")
    }
    let webExists = FileManager.default.isReadableFile(atPath: CorridorSetupEngine.bundledWebDirURL().appendingPathComponent("local_server.py").path)
    let ok = binExists && linkPointsToCorridor
    let report: [String: Any] = [
        "ok": ok,
        "app": CorridorSetupEngine.appDisplayName,
        "bundle_id": CorridorSetupEngine.bundleIdentifier,
        "version": CorridorSetupEngine.targetVersion,
        "bundled_cli_exists": binExists,
        "bundled_corridor_symlink": linkPointsToCorridor,
        "bundled_web_exists": webExists
    ]
    if let json = try? JSONSerialization.data(withJSONObject: report, options: [.sortedKeys]) {
        FileHandle.standardOutput.write(json)
        FileHandle.standardOutput.write(Data("\n".utf8))
    }
    exit(ok ? 0 : 1)
}

if let testHomeIdx = cliArgs.firstIndex(of: "--test-configure-home"), testHomeIdx + 1 < cliArgs.count {
    // Headless test entry. Without --cli-path it runs appConfigure, exactly what the buttons run
    // (bundled CLI only, CLI install first); HOME must equal the test home so the install step can
    // never touch a real home. --cli-path is TEST-ONLY: it runs setup-agents from that CLI directly,
    // with no install step, for an executable that is not inside an app bundle.
    func argValue(_ flag: String) -> String? {
        guard let idx = cliArgs.firstIndex(of: flag), idx + 1 < cliArgs.count else { return nil }
        return cliArgs[idx + 1]
    }
    let fakeHome = URL(fileURLWithPath: cliArgs[testHomeIdx + 1], isDirectory: true)
    let targets = cliArgs.contains("--detected-only")
        ? CorridorSetupEngine.AIClient.allCases.filter { $0.isDetected(homeDir: fakeHome, allowSystemApps: false) }
        : CorridorSetupEngine.AIClient.allCases
    do {
        let result: CorridorSetupEngine.SetupResult
        if let testCLI = argValue("--cli-path") {
            result = try CorridorSetupEngine.configureClients(
                targets, homeDir: fakeHome, commandPath: argValue("--command-path") ?? "/usr/local/bin/laconiq-corridor",
                cliPath: URL(fileURLWithPath: testCLI))
        } else {
            guard URL(fileURLWithPath: CorridorSetupEngine.homeDirectory.path).standardizedFileURL.path == fakeHome.standardizedFileURL.path else {
                throw NSError(domain: CorridorSetupEngine.bundleIdentifier, code: 7, userInfo: [NSLocalizedDescriptionKey: "--test-configure-home without --cli-path needs HOME set to the test home."])
            }
            result = try CorridorSetupEngine.appConfigure(targets, homeDir: fakeHome, commandPath: argValue("--command-path"))
        }
        let report: [String: Any] = [
            "ok": true, "configured": result.configured.count, "configuredClients": result.configured,
            "skippedClients": result.skipped.map { ["client": $0.client, "code": $0.code, "reason": $0.reason] }
        ]
        if let json = try? JSONSerialization.data(withJSONObject: report, options: [.sortedKeys]) {
            FileHandle.standardOutput.write(json)
            FileHandle.standardOutput.write(Data("\n".utf8))
        }
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("Error: \(error.localizedDescription)\n".utf8))
        exit(1)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = CorridorSetupAppDelegate()
app.delegate = delegate
app.run()
