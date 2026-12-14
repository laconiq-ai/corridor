import Foundation
#if canImport(Darwin)
import Darwin
#endif
import LaconiqCore
#if os(macOS)
import LaconiqMacOS
#endif

// Release follow-ups on cc56421 (S1, S4 to S7). The tests use only behaviour present at cc56421, so they
// compile there and fail. S2 (SIGTERM lock release) was reverted; the startup sweep covers that case.

private func smallRepoRoot(filePath: String = #filePath) -> URL {
    URL(fileURLWithPath: filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
}

private func smallWrite(_ url: URL, _ text: String) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
}

private func smallRunTool(_ exe: String, _ args: [String]) throws -> (Int32, String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    let errP = Pipe()
    p.standardOutput = FileHandle.nullDevice; p.standardError = errP
    try p.run()
    let err = errP.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: err, as: UTF8.self))
}

private func skipped(_ out: String) -> [String: String] {
    let json = (try? JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any]) ?? [:]
    var map: [String: String] = [:]
    for rec in (json["skippedClients"] as? [[String: Any]]) ?? [] {
        if let c = rec["client"] as? String { map[c] = rec["code"] as? String ?? "" }
    }
    return map
}

private func configured(_ out: String) -> Set<String> {
    let json = (try? JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any]) ?? [:]
    return Set(((json["clients"] as? [[String: Any]]) ?? []).compactMap { $0["client"] as? String })
}


func registerSmallIssuesTests(_ runner: TestRunner) {
    #if os(macOS)
    runner.run("S1: corridor up skips a client whose config folder is read-only (ERR_CONFIG_WRITE_FAILED) and configures the rest") {
        try withTempDir { dir in
            let cli = try CorridorCLI(dir: dir)
            let home = dir.appendingPathComponent("home")
            try FileManager.default.createDirectory(at: home.appendingPathComponent("Projects/demo"), withIntermediateDirectories: true)
            let cursorDir = home.appendingPathComponent(".cursor")
            let cursorConfig = cursorDir.appendingPathComponent("mcp.json")
            let original = Data("{\"mcpServers\":{\"other\":{\"command\":\"keep-me\"}}}\n".utf8)
            try FileManager.default.createDirectory(at: cursorDir, withIntermediateDirectories: true)
            try original.write(to: cursorConfig)
            try FileManager.default.createDirectory(at: home.appendingPathComponent(".codex"), withIntermediateDirectories: true)
            _ = chmod(cursorDir.path, 0o555)
            defer { _ = chmod(cursorDir.path, 0o755) }

            let (code, out, err) = try cli.run(["up", "--workspace", "~/Projects/demo", "--no-dashboard"])
            try checkEqual(code, 0, "up must finish for the other clients: \(err)")
            try checkEqual(skipped(out)["cursor"], "ERR_CONFIG_WRITE_FAILED", "cursor must be skipped: \(out) \(err)")
            try check(configured(out).contains("codex"), "codex must still be configured: \(out)")
            try checkEqual(try Data(contentsOf: cursorConfig), original, "cursor config must be unchanged")
            try checkEqual(try FileManager.default.contentsOfDirectory(atPath: cursorDir.path), ["mcp.json"], "nothing new in the read-only folder")
            try check(err.contains("ERR_CONFIG_WRITE_FAILED"), "a warning naming the code must go to stderr: \(err)")
        }
    }

    runner.run("S1: corridor up skips invalid JSON and invalid TOML configs (ERR_CONFIG_PARSE_FAILED), file untouched, others configured") {
        try withTempDir { dir in
            let cli = try CorridorCLI(dir: dir)
            let home = dir.appendingPathComponent("home")
            try FileManager.default.createDirectory(at: home.appendingPathComponent("Projects/demo"), withIntermediateDirectories: true)
            let desktopConfig = home.appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json")
            try smallWrite(desktopConfig, "{not json")
            let codexConfig = home.appendingPathComponent(".codex/config.toml")
            try smallWrite(codexConfig, "{not toml\n")
            try FileManager.default.createDirectory(at: home.appendingPathComponent(".cursor"), withIntermediateDirectories: true)

            let (code, out, err) = try cli.run(["up", "--workspace", "~/Projects/demo", "--no-dashboard"])
            try checkEqual(code, 0, "up must finish: \(err)")
            let skips = skipped(out)
            try checkEqual(skips["claude"], "ERR_CONFIG_PARSE_FAILED", "Claude Desktop must be skipped: \(out) \(err)")
            try checkEqual(skips["codex"], "ERR_CONFIG_PARSE_FAILED", "Codex must be skipped: \(out)")
            try check(configured(out).contains("cursor"), "cursor must still be configured: \(out)")
            try checkEqual(try String(contentsOf: desktopConfig, encoding: .utf8), "{not json")
            try checkEqual(try String(contentsOf: codexConfig, encoding: .utf8), "{not toml\n")

            // Each of these is invalid TOML and must be skipped with the file left byte-identical.
            for bad in ["key =\n", "[unclosed\n", "a = \"open\n", "a = [1, 2\n",
                        "[mcp_servers.x]\ncommand = \"a\"\n[mcp_servers.x]\ncommand = \"b\"\n",
                        "value = \"\\q\"\n", "value = \"\\u12\"\n", "a = 1\n\"a\" = 2\n",
                        "[x]\nk = 1\n[\"x\"]\nj = 2\n",
                        "d = 2026-99-99\n", "d = 2026-02-30\n", "t = 25:00:00\n",
                        "a = " + String(repeating: "[", count: 10_000) + String(repeating: "]", count: 10_000) + "\n",
                        "a = " + String(repeating: "{ b = ", count: 10_000) + "1" + String(repeating: " }", count: 10_000) + "\n"] {
                try smallWrite(codexConfig, bad)
                let (bCode, bOut, bErr) = try cli.run(["up", "--workspace", "~/Projects/demo", "--no-dashboard"])
                try checkEqual(bCode, 0, bErr)
                try checkEqual(skipped(bOut)["codex"], "ERR_CONFIG_PARSE_FAILED", "invalid TOML \(String(bad.prefix(60)).debugDescription) must be skipped: \(bOut.prefix(400))")
                try checkEqual(try String(contentsOf: codexConfig, encoding: .utf8), bad, "invalid TOML must be untouched")
            }

            // Control: realistic valid TOML (multi-line array, value with '=', multi-line string) is configured.
            let valid = """
            # Codex settings
            model = "o3"
            leap = 2024-02-29T23:59:60Z
            local = 07:32:00.5
            offset = 1979-05-27T00:32:00-07:00
            title = "caf\u{e9} \\u00e9 tab\\t quote\\" \\U0001F600"
            approval_policy = 'on-request'
            max_tokens = 4_096
            temperature = 0.2
            enabled = true
            updated = 2026-12-01T10:00:00Z

            [mcp_servers.other]
            command = "x"
            args = [
              "a",   # first
              "b=c",
            ]
            env = { KEY_NAME = "v", "quoted key" = 'w' }

            [profiles."p"]
            notes = \"\"\"
            a line without an equals sign
            \"\"\"

            [[hooks]]
            name = "one"
            [[hooks]]
            name = "two"
            """
            try smallWrite(codexConfig, valid + "\n")
            let (code2, out2, err2) = try cli.run(["up", "--workspace", "~/Projects/demo", "--no-dashboard"])
            try checkEqual(code2, 0, err2)
            try check(configured(out2).contains("codex"), "valid TOML must be configured: \(out2) \(err2)")
            let text = try String(contentsOf: codexConfig, encoding: .utf8)
            try check(text.contains("[mcp_servers.other]") && text.contains("laconiq-corridor"), "existing tables kept and entry added: \(text)")
            // Corridor's own output must be accepted on the next run (idempotent re-run).
            let (code3, out3, err3) = try cli.run(["up", "--workspace", "~/Projects/demo", "--no-dashboard"])
            try checkEqual(code3, 0, err3)
            try check(configured(out3).contains("codex"), "a config Corridor wrote must be accepted again: \(out3) \(err3)")
        }
    }

    runner.run("S1: TOMLStructureCheck accepts only TOML 1.0 escapes, compares decoded keys, and survives a time-bounded fuzz") {
        let cases: [(String, Bool)] = [
            ("value = \"\\q\"\n", false), ("value = \"\\u12\"\n", false), ("value = \"\\uD800\"\n", false),
            ("value = \"\\UFFFFFFFF\"\n", false), ("value = \"\"\"\n\\q\n\"\"\"\n", false),
            ("a = 1\n\"a\" = 2\n", false), ("a = 1\n'a' = 2\n", false), ("[x]\n[\"x\"]\n", false), ("[x]\n['x']\n", false),
            ("[\"a\\u0062\"]\n[ab]\n", false),
            ("value = \"caf\u{e9}\"\n", true), ("value = \"\\u00e9 \\t \\\" \\\\ \\U0001F600\"\n", true),
            ("value = 'C:\\q\\path'\n", true), ("value = \"\"\"\none \\\n   two\n\"\"\"\n", true),
            ("[x]\n[y]\n\"z\" = 1\n'w' = 2\n", true), ("key =\n", false),
            ("d = 2026-99-99\n", false), ("d = 2026-02-30\n", false), ("d = 2023-02-29\n", false), ("t = 25:00:00\n", false),
            ("t = 12:60:00\n", false), ("t = 12:00:61\n", false), ("d = 2026-01-01T00:00:00+24:00\n", false),
            ("d = 2024-02-29T23:59:60Z\n", true), ("d = 2000-02-29\n", true), ("d = 1979-05-27 07:32:00.999-07:00\n", true),
            ("a = " + String(repeating: "[", count: 32) + String(repeating: "]", count: 32) + "\n", true),
            ("a = " + String(repeating: "[", count: 33) + String(repeating: "]", count: 33) + "\n", false),
            ("a = " + String(repeating: "[", count: 10_000) + String(repeating: "]", count: 10_000) + "\n", false),
            ("a = " + String(repeating: "{ b = ", count: 10_000) + "1" + String(repeating: " }", count: 10_000) + "\n", false)
        ]
        for (text, expected) in cases {
            try checkEqual(TOMLStructureCheck.accepts(text), expected, "accepts(\(text.debugDescription))")
        }

        // Fuzz: truncations, byte mutations and random TOML-ish text. Must never crash or hang.
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        let seed = Array("model = \"o3\"\n[a.\"b\"]\nx = [1, 2.5e3, true, 'l', \"\\u00e9\", { k = 0x1F }]\nt = 1979-05-27 07:32:00Z\ns = \"\"\"\nm \\\n  n\"\"\"\n[[h]]\ny = -inf # c\n")
        let alphabet = Array("[]{}=\"'\\#.,: \t\nabcxyzu0123456789+-_eE\u{e9}")
        let started = Date()
        for round in 0..<600 {
            var input: [Character]
            switch round % 3 {
            case 0: input = Array(seed.prefix(Int(next() % UInt64(seed.count + 1))))
            case 1:
                input = seed
                for _ in 0..<(1 + Int(next() % 6)) {
                    input[Int(next() % UInt64(input.count))] = alphabet[Int(next() % UInt64(alphabet.count))]
                }
            default:
                input = (0..<Int(next() % 80)).map { _ in alphabet[Int(next() % UInt64(alphabet.count))] }
            }
            _ = TOMLStructureCheck.accepts(String(input))
        }
        try check(Date().timeIntervalSince(started) < 10, "fuzz must finish quickly (no hang): \(Date().timeIntervalSince(started)) s")
        try check(TOMLStructureCheck.accepts(String(seed)), "control: the fuzz seed itself is valid TOML")
    }

    #endif

    runner.run("S5: docs/uninstall.md says ~/Projects/my-app is kept on purpose and an empty ~/.laconiq may remain") {
        let doc = try String(contentsOf: smallRepoRoot().appendingPathComponent("docs/uninstall.md"), encoding: .utf8)
        try check(doc.contains("`~/Projects/my-app`") && doc.contains("Delete it only if you want"), "workspace folder note missing")
        try check(doc.contains("empty `~/.laconiq`"), "empty ~/.laconiq note missing")
    }
}

final class HeldValue: @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?
    func set(_ v: String) { lock.lock(); value = v; lock.unlock() }
    func get() -> String? { lock.lock(); defer { lock.unlock() }; return value }
}
