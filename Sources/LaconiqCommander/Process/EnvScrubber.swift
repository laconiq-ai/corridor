import Foundation

/// Scrubs host and caller-supplied environment dictionaries down to a minimal,
/// deterministic child environment for LaconIQ Corridor managed processes.
public enum EnvScrubber {
    public static let defaultSafePath = "/usr/bin:/bin:/usr/sbin:/sbin"

    /// Folders searched before the system ones so agents find the user's tools by name
    /// (Homebrew, /usr/local, ~/.local/bin). Only folders that exist are added. None of
    /// them is writable from inside the process sandbox.
    public static func toolSearchPath(
        home: String,
        isDirectory: (String) -> Bool = { path in
            var isDir: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
        }
    ) -> String {
        let candidates = ["/opt/homebrew/bin", "/opt/homebrew/sbin", "/usr/local/bin"]
            + (home.hasPrefix("/") ? ["\(home)/.local/bin"] : [])
        var parts: [String] = []
        for dir in candidates where !parts.contains(dir) && isDirectory(dir) {
            parts.append(dir)
        }
        return (parts + [defaultSafePath]).joined(separator: ":")
    }

    public static let blockedExactKeys: Set<String> = [
        "SSH_AUTH_SOCK",
        "GIT_ASKPASS",
        "SSH_ASKPASS",
        "SUDO_ASKPASS",
        "BASH_ENV",
        "ENV",
        "ZDOTDIR",
        "NODE_OPTIONS",
        "PYTHONSTARTUP",
        "PYTHONPATH",
        "PERL5OPT",
        "RUBYOPT",
        "JAVA_TOOL_OPTIONS"
    ]

    public static let blockedSubstrings: [String] = [
        "SECRET",
        "TOKEN",
        "PASS",
        "KEY",
        "DSN",
        "CREDENTIAL",
        "COOKIE",
        "AUTH",
        "PRIVATE",
        "BEARER"
    ]

    public static func isKeyAllowed(_ rawKey: String) -> Bool {
        if rawKey.isEmpty || rawKey.utf8.contains(0) || rawKey.contains("=") {
            return false
        }
        let upper = rawKey.uppercased()
        if upper.hasPrefix("DYLD_") || upper.hasPrefix("LD_") {
            return false
        }
        if blockedExactKeys.contains(upper) {
            return false
        }
        for needle in blockedSubstrings where upper.contains(needle) {
            return false
        }
        return true
    }

    public static func buildCleanEnvironment(
        hostEnv: [String: String] = ProcessInfo.processInfo.environment,
        extraEnv: [String: String] = [:]
    ) -> [String: String] {
        let home = sanitizeBaseValue(hostEnv["HOME"], fallback: NSHomeDirectory())
        var clean: [String: String] = [
            "PATH": toolSearchPath(home: home),
            "HOME": home,
            "TMPDIR": sanitizeBaseValue(
                hostEnv["TMPDIR"],
                fallback: FileManager.default.temporaryDirectory.path
            ),
            "LANG": "en_US.UTF-8",
            "TERM": "xterm-256color",
            "USER": sanitizeBaseValue(hostEnv["USER"], fallback: NSUserName())
        ]

        for (key, value) in extraEnv {
            guard isKeyAllowed(key), !value.utf8.contains(0) else {
                continue
            }
            if key.uppercased() == "PATH" {
                guard key == "PATH", isSafePathOverride(value) else {
                    continue
                }
            }
            clean[key] = value
        }

        return clean
    }

    private static func sanitizeBaseValue(_ candidate: String?, fallback: String) -> String {
        guard let candidate, !candidate.isEmpty, !candidate.utf8.contains(0) else {
            return fallback
        }
        return candidate
    }

    private static func isSafePathOverride(_ pathValue: String) -> Bool {
        guard !pathValue.isEmpty, !pathValue.utf8.contains(0) else {
            return false
        }
        let entries = pathValue.split(separator: ":", omittingEmptySubsequences: false)
        guard !entries.isEmpty else {
            return false
        }
        for entry in entries {
            guard !entry.isEmpty, entry.hasPrefix("/") else {
                return false
            }
            for segment in entry.split(separator: "/", omittingEmptySubsequences: false).dropFirst() {
                if segment == "." || segment == ".." {
                    return false
                }
            }
        }
        return true
    }
}
