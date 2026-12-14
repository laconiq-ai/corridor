import Foundation
#if canImport(Darwin)
import Darwin
#endif

// D6: the macOS app's Configure buttons must use the CLI's setup-agents path. Drives the compiled app
// through its headless `--test-configure-home` entry and the CLI on an identical sandbox, and compares.
// Uses only test-side code, so it also compiles at 76c41b7, where the app used its own writer and fails.

#if os(macOS)
private func runTool(_ exe: String, _ args: [String], env: [String: String]? = nil) throws -> (Int32, String, String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    if let env { p.environment = env }
    let outP = Pipe(), errP = Pipe()
    p.standardInput = FileHandle.nullDevice; p.standardOutput = outP; p.standardError = errP
    try p.run()
    var errData = Data()
    let errDone = DispatchSemaphore(value: 0)
    DispatchQueue.global().async { errData = errP.fileHandleForReading.readDataToEndOfFile(); errDone.signal() }
    let out = outP.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit(); errDone.wait()
    return (p.terminationStatus, String(decoding: out, as: UTF8.self), String(decoding: errData, as: UTF8.self))
}

/// Sandbox HOME with one client per hazard, plus two healthy clients that must still be configured.
private struct HazardHome {
    let home: URL
    let symlinkTarget: URL
    var claudeCode: URL { home.appendingPathComponent(".claude.json") }
    var codex: URL { home.appendingPathComponent(".codex/config.toml") }
    var cursor: URL { home.appendingPathComponent(".cursor/mcp.json") }
    var geminiDir: URL { home.appendingPathComponent(".gemini") }
    var gemini: URL { geminiDir.appendingPathComponent("settings.json") }
    var antigravity: URL { geminiDir.appendingPathComponent("antigravity/mcp_config.json") }
    var claudeDesktop: URL { home.appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json") }
    var hazards: [URL] { [symlinkTarget, codex, cursor, gemini] }

    init(_ root: URL) throws {
        home = root.appendingPathComponent("home", isDirectory: true)
        symlinkTarget = root.appendingPathComponent("dotfiles/claude.json")
        let fm = FileManager.default
        for d in [symlinkTarget.deletingLastPathComponent(), home.appendingPathComponent(".codex"), home.appendingPathComponent(".cursor"),
                  antigravity.deletingLastPathComponent(), claudeDesktop.deletingLastPathComponent()] {
            try fm.createDirectory(at: d, withIntermediateDirectories: true)
        }
        try Data("{\"theme\":\"linked\"}\n".utf8).write(to: symlinkTarget)
        try fm.createSymbolicLink(atPath: claudeCode.path, withDestinationPath: symlinkTarget.path)
        try Data("model = \"gpt-5\"\nkey =\n".utf8).write(to: codex)
        try Data("{\"mcpServers\":{}}\n".utf8).write(to: cursor)
        try Data("{\"selectedAuthType\":\"oauth\"}\n".utf8).write(to: gemini)
        try Data("{\"mcpServers\":{\"keep\":{\"command\":\"deno\"}}}\n".utf8).write(to: antigravity)
        try Data("{\"theme\":\"dark\"}\n".utf8).write(to: claudeDesktop)
        _ = chmod(cursor.path, 0o000)     // unreadable
        _ = chmod(geminiDir.path, 0o555)  // read-only directory (antigravity below it stays writable)
    }

    func restorePermissions() {
        _ = chmod(geminiDir.path, 0o755)
        _ = chmod(cursor.path, 0o644)
    }

    func snapshot() -> [String: Data?] {
        restorePermissions()
        defer { _ = chmod(cursor.path, 0o000); _ = chmod(geminiDir.path, 0o555) }
        var out: [String: Data?] = [:]
        for url in hazards { out[url.path] = try? Data(contentsOf: url) }
        return out
    }
}

private func skipCodes(_ json: String, key: String) -> [String: String] {
    guard let obj = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else { return [:] }
    var map: [String: String] = [:]
    for rec in (obj[key] as? [[String: Any]]) ?? [] {
        if let c = rec["client"] as? String { map[c] = rec["code"] as? String ?? "" }
    }
    return map
}
#endif

func registerAppConfigureTests(_ runner: TestRunner) {
    #if os(macOS)
    runner.run("D6: app Configure uses the CLI path: symlink, invalid TOML, unreadable and read-only-dir clients are skipped with the CLI's codes, files untouched, others configured with backups") {
        try withTempDir { dir in
            let repoRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            let cli = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("laconiq-corridor").path
            try check(FileManager.default.isExecutableFile(atPath: cli), "laconiq-corridor binary not built at \(cli)")
            let appBin = dir.appendingPathComponent("AppConfigureBin").path
            let (cc, _, cErr) = try runTool("/usr/bin/swiftc", ["-framework", "AppKit", "-framework", "ApplicationServices",
                                                                 repoRoot.appendingPathComponent("scripts/macos-app/LaconIQCorridorApp.swift").path, "-o", appBin])
            try checkEqual(cc, 0, "app failed to compile: \(cErr)")

            let appSide = try HazardHome(dir.appendingPathComponent("app"))
            let cliSide = try HazardHome(dir.appendingPathComponent("cli"))
            defer { appSide.restorePermissions(); cliSide.restorePermissions() }
            let before = appSide.snapshot()

            var env = ProcessInfo.processInfo.environment
            env["HOME"] = appSide.home.path
            let (aCode, aOut, aErr) = try runTool(appBin, ["--test-configure-home", appSide.home.path, "--command-path", "/bin/true", "--cli-path", cli], env: env)
            env["HOME"] = cliSide.home.path
            let (lCode, lOut, lErr) = try runTool(cli, ["setup-agents", "--home", cliSide.home.path, "--command-path", "/bin/true", "--use-grants"], env: env)
            try checkEqual(lCode, 0, "CLI setup-agents failed: \(lErr)")
            try checkEqual(aCode, 0, "app configure must finish the run despite skipped clients: \(aOut) \(aErr)")

            let cliSkips = skipCodes(lOut, key: "skippedClients")
            let appSkips = skipCodes(aOut, key: "skippedClients")
            try checkEqual(Set(cliSkips.keys), ["claude-code", "codex", "cursor", "gemini"], "CLI reference skips: \(lOut)")
            try checkEqual(appSkips, cliSkips, "app must report the CLI's skip codes")

            var linkInfo = stat()
            try check(lstat(appSide.claudeCode.path, &linkInfo) == 0 && (linkInfo.st_mode & S_IFMT) == S_IFLNK, "symlinked ~/.claude.json must stay a link")
            let after = appSide.snapshot()
            for url in appSide.hazards {
                try check(after[url.path] == before[url.path], "\(url.lastPathComponent) must be byte-identical after a skip")
            }
            for healthy in [appSide.claudeDesktop, appSide.antigravity] {
                let text = ((try? String(contentsOf: healthy, encoding: .utf8)) ?? "").replacingOccurrences(of: "\\/", with: "/")
                try check(text.contains("laconiq-corridor") && text.contains("/bin/true"), "\(healthy.lastPathComponent) must be configured: \(text)")
            }
            try check(((try? String(contentsOf: appSide.antigravity, encoding: .utf8)) ?? "").contains("deno"), "existing server kept")
            let backups = (try? FileManager.default.contentsOfDirectory(atPath: appSide.home.appendingPathComponent(".laconiq/corridor/backups").path)) ?? []
            try check(backups.contains { $0.hasPrefix("claude-") } && backups.contains { $0.hasPrefix("antigravity-") },
                      "backups must be taken before editing, found \(backups)")
        }
    }
    #endif
}
