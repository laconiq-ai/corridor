import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import LaconiqCore
import LaconiqCommander

public func registerPathJailAndDenylistTests(_ runner: TestRunner) {
    runner.run("PathJail rejects empty, system, and unscoped home allow-roots and blocks symlink, traversal, hardlink, and FIFO escapes") {
        try checkThrows({ try PathJail(allowRoots: []) }, as: CommanderError.self) { err in
            try checkEqual(err.code, .invalidAllowRoot)
        }
        try checkThrows({ try PathJail(allowRoots: ["/"]) }, as: CommanderError.self) { err in
            try checkEqual(err.code, .invalidAllowRoot)
        }
        try checkThrows({ try PathJail(allowRoots: ["/etc"]) }, as: CommanderError.self) { err in
            try checkEqual(err.code, .invalidAllowRoot)
        }
        try checkThrows({ try PathJail(allowRoots: [NSHomeDirectory()]) }, as: CommanderError.self) { err in
            try checkEqual(err.code, .invalidAllowRoot)
        }

        try withTempDir { dir in
            let jailDir = dir.appendingPathComponent("workspace", isDirectory: true)
            let outsideDir = dir.appendingPathComponent("outside", isDirectory: true)
            try FileManager.default.createDirectory(at: jailDir, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: outsideDir, withIntermediateDirectories: true)

            let outsideSecret = outsideDir.appendingPathComponent("note.txt")
            try Data("outside".utf8).write(to: outsideSecret)

            let jail = try PathJail(allowRoots: [jailDir.path])
            let normalFile = jailDir.appendingPathComponent("hello.swift")
            try Data("let x = 1\n".utf8).write(to: normalFile)
            let resolved = try jail.resolveExisting("hello.swift", allowDirectory: false)
            try checkEqual(resolved.relativePath, "hello.swift")

            // Parent traversal blocked
            try checkThrows({ try jail.resolveExisting("../outside/note.txt") }, as: CommanderError.self) { err in
                try checkEqual(err.code, .fsOutsideAllowRoot)
            }

            // Symlink inside jail pointing outside blocked via O_NOFOLLOW
            let escapeLink = jailDir.appendingPathComponent("escape_link.txt").path
            try checkEqual(symlink(outsideSecret.path, escapeLink), 0)
            try checkThrows({ try jail.resolveExisting("escape_link.txt") }, as: CommanderError.self) { err in
                try checkEqual(err.code, .fsOutsideAllowRoot)
            }

            // Hardlinked regular file (st_nlink == 2) blocked
            let hardLinkPath = outsideDir.appendingPathComponent("hardlink.swift").path
            try checkEqual(link(normalFile.path, hardLinkPath), 0)
            defer { _ = unlink(hardLinkPath) }
            try checkThrows({ try jail.resolveExisting("hello.swift") }, as: CommanderError.self) { err in
                try checkEqual(err.code, .fsSpecialOrHardlinkDenied)
            }

            // Special FIFO node blocked
            let fifoPath = jailDir.appendingPathComponent("pipe.fifo").path
            try checkEqual(mkfifo(fifoPath, mode_t(0o600)), 0)
            try checkThrows({ try jail.resolveExisting("pipe.fifo") }, as: CommanderError.self) { err in
                try checkEqual(err.code, .fsSpecialOrHardlinkDenied)
            }
        }
    }

    runner.run("SecretFileDenylist enforces case-insensitive and Unicode NFC/NFD credential blocking") {
        let deniedSamples = [
            ".env",
            ".ENV",
            "config/.env.production",
            ".ssh/id_ed25519",
            "keys/tls.pem",
            "certs/client.p12",
            "Library/Keychains/login.keychain-db",
            "Application Support/Google/Chrome/Default/Cookies",
            ".docker/config.json",
            "credentials.json",
            "token_secret.key",
            "/tmp/laconiq-corridor-501/approvals/ticket-1.json",
            "/private/tmp/laconiq-corridor-501/audit.jsonl",
            "home/.laconiq/corridor/grants.json"
        ]
        for path in deniedSamples {
            try check(SecretFileDenylist.isDenied(path: path), "Expected denied: \(path)")
            try checkThrows({ try SecretFileDenylist.assertAllowed(path: path) }, as: CommanderError.self) { err in
                try checkEqual(err.code, .fsSecretDenylist)
            }
        }

        let nfdKey = "caf\u{0065}\u{0301}.key"
        try check(SecretFileDenylist.isDenied(path: nfdKey))
        try check(!SecretFileDenylist.isDenied(path: "Projects/laconiq-corridor-v1.3/README.md"))
        try check(!SecretFileDenylist.isDenied(path: "Sources/Main.swift"))
        try check(!SecretFileDenylist.isDenied(path: "docs/README.md"))
    }

    runner.run("PathJail allows explicit /tmp and /private/tmp roots while blocking Corridor internal runtime storage") {
        let jailViaTmp = try PathJail(allowRoots: ["/tmp"])
        let jailViaPrivTmp = try PathJail(allowRoots: ["/private/tmp"])
        let probeDir = URL(fileURLWithPath: "/private/tmp/corridor-tmp-root-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: probeDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: probeDir) }
        let probeFile = probeDir.appendingPathComponent("ok.txt")
        try Data("tmp-ok\n".utf8).write(to: probeFile)

        let tmpAliasPath = "/tmp/" + probeDir.lastPathComponent + "/ok.txt"
        let r1 = try jailViaTmp.resolveExisting(tmpAliasPath, allowDirectory: false)
        let r2 = try jailViaPrivTmp.resolveExisting(tmpAliasPath, allowDirectory: false)
        try checkEqual(r1.realPath, probeFile.path)
        try checkEqual(r2.realPath, probeFile.path)

        try checkThrows({ try jailViaTmp.resolveExisting("/tmp/laconiq-corridor-\(getuid())/approvals/ticket.json") }, as: CommanderError.self) { err in
            try checkEqual(err.code, .fsSecretDenylist)
        }
    }
}
