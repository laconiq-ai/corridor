import Foundation
import LaconiqCore

// Packaging round 2 (Codex blockers on 49aad74): an incomplete dashboard source could still be packaged,
// and `corridor up` edited AI-app configs even when their backup failed. Uses only API present at
// 49aad74, so it compiles there, where these tests fail.

private func repoRoot(filePath: String = #filePath) -> URL {
    URL(fileURLWithPath: filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
}

private func runTool(_ exe: String, _ args: [String], env extra: [String: String] = [:]) throws -> (Int32, String, String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    var env = ProcessInfo.processInfo.environment
    extra.forEach { env[$0.key] = $0.value }
    p.environment = env
    let outP = Pipe(), errP = Pipe()
    p.standardOutput = outP; p.standardError = errP
    try p.run()
    let out = outP.fileHandleForReading.readDataToEndOfFile(), err = errP.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: out, as: UTF8.self), String(decoding: err, as: UTF8.self))
}

private func writeFile(_ url: URL, _ text: String) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
}

/// A minimal dashboard source that passes the check: every required file and a file in each asset dir.
private func makeCompleteWebSource(_ dir: URL) throws {
    try writeFile(dir.appendingPathComponent("server.py"), "import json\nfrom local_dashboard_api import X\nimport relay_metering, relay_oauth, relay_tunnel_hub\n")
    try writeFile(dir.appendingPathComponent("local_dashboard_api.py"), "from local_store_io import Y\nX = 1\n")
    try writeFile(dir.appendingPathComponent("local_server.py"), "import json\nfrom local_dashboard_api import X\nfrom portal_http import Z\n")
    try writeFile(dir.appendingPathComponent("portal_http.py"), "import json\nZ = 1\n")
    for mod in ["local_store_io", "relay_metering", "relay_oauth", "relay_tunnel_hub"] {
        try writeFile(dir.appendingPathComponent("\(mod).py"), "import os\nY = 1\n")
    }
    try writeFile(dir.appendingPathComponent("LICENSE"), "Apache License\n")
    try writeFile(dir.appendingPathComponent("NOTICE"), "notice\n")
    try writeFile(dir.appendingPathComponent("public/index.html"), "<html></html>\n")
    for sub in ["styles/portal.css", "scripts/portal.js", "brand/icon.png", "media/demo.mp4"] {
        try writeFile(dir.appendingPathComponent("public/\(sub)"), "x\n")
    }
}

func registerPackagingRound2Tests(_ runner: TestRunner) {
    #if os(macOS)
    runner.run("PKG3 B2: corridor up never follows or replaces a symlinked config, dangling or not") {
        try withTempDir { dir in
            let cli = try CorridorCLI(dir: dir)
            let home = dir.appendingPathComponent("home")
            let fm = FileManager.default
            try fm.createDirectory(at: home.appendingPathComponent("Projects/demo"), withIntermediateDirectories: true)
            try fm.createDirectory(at: home.appendingPathComponent(".cursor"), withIntermediateDirectories: true)
            try fm.createDirectory(at: home.appendingPathComponent(".codex"), withIntermediateDirectories: true)
            let cursorLink = home.appendingPathComponent(".cursor/mcp.json")
            let danglingTarget = dir.appendingPathComponent("dotfiles/cursor-mcp.json").path
            try fm.createSymbolicLink(atPath: cursorLink.path, withDestinationPath: danglingTarget)
            let realTarget = dir.appendingPathComponent("codex-real.toml")
            let realBytes = Data("[mcp_servers.other]\ncommand = \"keep-me\"\n".utf8)
            try realBytes.write(to: realTarget)
            let codexLink = home.appendingPathComponent(".codex/config.toml")
            try fm.createSymbolicLink(atPath: codexLink.path, withDestinationPath: realTarget.path)

            let (code, out, err) = try cli.run(["up", "--workspace", "~/Projects/demo", "--config-dir", dir.appendingPathComponent("cfg").path, "--no-dashboard"])
            try checkEqual(code, 0, "up must finish: \(err)")
            try checkEqual(try fm.destinationOfSymbolicLink(atPath: cursorLink.path), danglingTarget, "dangling link must stay a link to the same target")
            try check(!fm.fileExists(atPath: danglingTarget), "the dangling link's target must not be created")
            try checkEqual(try fm.destinationOfSymbolicLink(atPath: codexLink.path), realTarget.path, "link to a real file must stay a link")
            try checkEqual(try Data(contentsOf: realTarget), realBytes, "the linked real file must be byte-identical")
            let json = (try JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any]) ?? [:]
            let skipped = ((json["skippedClients"] as? [[String: Any]]) ?? []).filter { $0["code"] as? String == "ERR_CONFIG_SYMLINK_SKIPPED" }
            let skippedNames = Set(skipped.compactMap { $0["client"] as? String })
            try checkEqual(skippedNames, ["cursor", "codex"], "both symlinked clients must be reported skipped: \(out)")
        }
    }

    runner.run("PKG2 B2: corridor up leaves a config untouched and reports the client skipped when its backup cannot be written") {
        try withTempDir { dir in
            let cli = try CorridorCLI(dir: dir)
            let home = dir.appendingPathComponent("home")
            let cfg = dir.appendingPathComponent("cfg")
            try FileManager.default.createDirectory(at: home.appendingPathComponent("Projects/demo"), withIntermediateDirectories: true)
            let cursorConfig = home.appendingPathComponent(".cursor/mcp.json")
            let original = Data("{\n  \"mcpServers\" : {\n    \"other\" : { \"command\" : \"keep-me\" }\n  }\n}\n".utf8)
            try FileManager.default.createDirectory(at: cursorConfig.deletingLastPathComponent(), withIntermediateDirectories: true)
            try original.write(to: cursorConfig)
            try FileManager.default.createDirectory(at: home.appendingPathComponent(".codex"), withIntermediateDirectories: true)
            let backups = cfg.appendingPathComponent("backups")
            try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
            _ = chmod(backups.path, 0o500)
            defer { _ = chmod(backups.path, 0o700) }

            let (code, out, err) = try cli.run(["up", "--workspace", "~/Projects/demo", "--config-dir", cfg.path, "--no-dashboard"])
            try checkEqual(code, 0, "up must finish for the other clients: \(err)")
            try checkEqual(try Data(contentsOf: cursorConfig), original, "Cursor config must be byte-identical when its backup failed")
            let json = (try JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any]) ?? [:]
            let skipped = (json["skippedClients"] as? [[String: Any]]) ?? []
            try check(skipped.contains { $0["client"] as? String == "cursor" && $0["code"] as? String == "ERR_CONFIG_BACKUP_FAILED" },
                      "cursor must be reported skipped with ERR_CONFIG_BACKUP_FAILED: \(out)")
            let configured = ((json["clients"] as? [[String: Any]]) ?? []).compactMap { $0["client"] as? String }
            try check(configured.contains("codex") && !configured.contains("cursor"), "codex (no prior content) is configured, cursor is not: \(configured)")
            try check(err.contains("ERR_CONFIG_BACKUP_FAILED"), "a warning naming the code must go to stderr: \(err)")
        }
    }

    runner.run("PKG2 B2: corridor up never rewrites a config it cannot read") {
        try withTempDir { dir in
            let cli = try CorridorCLI(dir: dir)
            let home = dir.appendingPathComponent("home")
            try FileManager.default.createDirectory(at: home.appendingPathComponent("Projects/demo"), withIntermediateDirectories: true)
            let cursorConfig = home.appendingPathComponent(".cursor/mcp.json")
            let original = Data("{\"mcpServers\":{\"other\":{\"command\":\"keep-me\"}}}\n".utf8)
            try FileManager.default.createDirectory(at: cursorConfig.deletingLastPathComponent(), withIntermediateDirectories: true)
            try original.write(to: cursorConfig)
            _ = chmod(cursorConfig.path, 0o000)
            let (code, out, err) = try cli.run(["up", "--workspace", "~/Projects/demo", "--config-dir", dir.appendingPathComponent("cfg").path, "--no-dashboard"])
            _ = chmod(cursorConfig.path, 0o600)
            try checkEqual(code, 0, "up must finish: \(err)")
            try checkEqual(try Data(contentsOf: cursorConfig), original, "an unreadable config must not be replaced")
            let json = (try JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any]) ?? [:]
            let skipped = (json["skippedClients"] as? [[String: Any]]) ?? []
            try check(skipped.contains { $0["client"] as? String == "cursor" && $0["code"] as? String == "ERR_CONFIG_BACKUP_FAILED" },
                      "unreadable cursor config must be reported skipped: \(out)")
        }
    }
    #endif
}
