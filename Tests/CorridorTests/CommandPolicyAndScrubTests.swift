import Foundation
import LaconiqCore
import LaconiqCommander

public func registerCommandPolicyAndScrubTests(_ runner: TestRunner) {
    runner.run("EnvScrubber strips secret, loader, and startup hooks while CommandPolicyGate enforces denylist and interpreter tickets") {
        let hostEnv: [String: String] = [
            "OPENAI_API_KEY": "sk-test-value",
            "AWS_SECRET_ACCESS_KEY": "aws-test-value",
            "GITHUB_TOKEN": "gh-test-value",
            "DATABASE_DSN": "postgres://localhost/db",
            "DYLD_INSERT_LIBRARIES": "/tmp/lib.dylib",
            "LD_PRELOAD": "/tmp/lib.so",
            "SSH_AUTH_SOCK": "/tmp/ssh.sock",
            "NODE_OPTIONS": "--inspect",
            "HOME": "/tmp/clean-home",
            "TMPDIR": "/tmp/clean-tmp",
            "USER": "tester"
        ]
        let clean = EnvScrubber.buildCleanEnvironment(
            hostEnv: hostEnv,
            extraEnv: ["OPENAI_API_KEY": "override", "CI": "1", "RUST_LOG": "debug"]
        )
        try check(clean["OPENAI_API_KEY"] == nil)
        try check(clean["AWS_SECRET_ACCESS_KEY"] == nil)
        try check(clean["GITHUB_TOKEN"] == nil)
        try check(clean["DATABASE_DSN"] == nil)
        try check(clean["DYLD_INSERT_LIBRARIES"] == nil)
        try check(clean["LD_PRELOAD"] == nil)
        try check(clean["SSH_AUTH_SOCK"] == nil)
        try check(clean["NODE_OPTIONS"] == nil)
        try checkEqual(clean["CI"], "1")
        try checkEqual(clean["RUST_LOG"], "debug")

        let gate = CommandPolicyGate(allowlistRules: [
            SignedCommandAllowlistRule(executableRealPath: "/bin/echo", allowedArgPrefixes: [["hello"]]),
            SignedCommandAllowlistRule(executableRealPath: "/bin/sh", allowedArgPrefixes: [["-c"]])
        ])

        for blocked in ["sudo", "osascript", "security", "screencapture", "corridor"] {
            try checkThrows({ try gate.validate(executable: blocked, arguments: []) }, as: CommanderError.self) { err in
                try checkEqual(err.code, .procCommandDenylist)
            }
        }
        try checkThrows({
            try gate.validate(executable: "/usr/sbin/diskutil", arguments: ["eraseDisk", "APFS", "Test", "disk99"])
        }, as: CommanderError.self) { err in
            try checkEqual(err.code, .procCommandDenylist)
        }
        try checkThrows({
            try gate.validate(executable: "/bin/dd", arguments: ["if=/dev/zero", "of=/dev/disk99"])
        }, as: CommanderError.self) { err in
            try checkEqual(err.code, .procCommandDenylist)
        }

        // Interpreters ALWAYS require a ticket even when present in allowlistRules
        let shSpec = try gate.validate(executable: "/bin/sh", arguments: ["-c", "echo hi"])
        try check(shSpec.isInterpreter)
        try check(shSpec.requiresTicket)

        // Non-interpreter matching signed allowlist skips ticket
        let echoSpec = try gate.validate(executable: "/bin/echo", arguments: ["hello", "world"])
        try check(!echoSpec.isInterpreter)
        try check(!echoSpec.requiresTicket)
    }
}
