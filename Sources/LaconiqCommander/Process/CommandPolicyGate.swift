import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import LaconiqCore

public struct SignedCommandAllowlistRule: Codable, Equatable, Sendable {
    public let executableRealPath: String
    public let allowedArgPrefixes: [[String]]

    public init(executableRealPath: String, allowedArgPrefixes: [[String]]) {
        self.executableRealPath = executableRealPath
        self.allowedArgPrefixes = allowedArgPrefixes
    }
}

public struct ValidatedCommandSpec: Equatable, Sendable {
    public let executableRealPath: String
    public let basename: String
    public let argv: [String]
    public let isInterpreter: Bool
    public let requiresTicket: Bool

    public init(
        executableRealPath: String,
        basename: String,
        argv: [String],
        isInterpreter: Bool,
        requiresTicket: Bool
    ) {
        self.executableRealPath = executableRealPath
        self.basename = basename
        self.argv = argv
        self.isInterpreter = isInterpreter
        self.requiresTicket = requiresTicket
    }
}

/// Validates process executables, resolves canonical paths, blocks dangerous commands,
/// and determines approval-ticket requirements for LaconIQ Corridor.
public final class CommandPolicyGate: @unchecked Sendable {
    private static let safeLookupDirs = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]

    /// Folders searched for a bare command name, in the same order as the child PATH: Homebrew,
    /// /usr/local/bin, then ~/.local/bin (only for an absolute home), then the system folders.
    public static func executableLookupDirectories(home: String) -> [String] {
        let userBin = home.hasPrefix("/") ? ["\(home)/.local/bin"] : []
        return Array(safeLookupDirs.prefix(2)) + userBin + Array(safeLookupDirs.dropFirst(2))
    }
    private static let maxEnvWrapperDepth = 4

    public static let blockedBasenames: Set<String> = [
        "sudo", "su", "doas", "pkexec", "security", "launchctl",
        "crontab", "at", "csrutil", "spctl", "dscl", "osascript",
        "screencapture", CorridorIdentity.command, CorridorIdentity.packageId
    ]

    public static let interpreterBasenames: Set<String> = [
        "sh", "bash", "zsh", "dash", "ksh", "csh", "tcsh", "fish",
        "python", "python3", "node", "ruby", "perl", "php", "lua", "swift"
    ]

    public let allowlistRules: [SignedCommandAllowlistRule]

    public init(allowlistRules: [SignedCommandAllowlistRule] = []) {
        self.allowlistRules = allowlistRules
    }

    public func validate(executable: String, arguments: [String]) throws -> ValidatedCommandSpec {
        try validateInternal(executable: executable, arguments: arguments, depth: 0)
    }

    private func validateInternal(
        executable: String,
        arguments: [String],
        depth: Int
    ) throws -> ValidatedCommandSpec {
        if executable.isEmpty || executable.utf8.contains(0) {
            throw ServiceError.invalidArgument(
                argument: "executable",
                reason: "Executable must be non-empty and free of NUL bytes."
            )
        }
        if arguments.contains(where: { $0.utf8.contains(0) }) {
            throw ServiceError.invalidArgument(
                argument: "arguments",
                reason: "Arguments must not contain NUL bytes."
            )
        }
        if executable == "." || executable == ".." || executable.hasSuffix("/") {
            throw ServiceError.invalidArgument(
                argument: "executable",
                reason: "Executable must designate a regular file."
            )
        }

        let requestedBasename = Self.extractBasename(executable)
        try Self.enforceDenylist(basename: requestedBasename, arguments: arguments)

        let realExec = try Self.resolveCanonicalExecutable(executable)
        let canonicalBasename = Self.extractBasename(realExec)
        try Self.enforceDenylist(basename: canonicalBasename, arguments: arguments)

        var wrappedInterpreter = false
        if canonicalBasename == "env" || requestedBasename == "env" {
            if let wrapped = try validateEnvWrappedTarget(arguments: arguments, depth: depth) {
                wrappedInterpreter = wrapped.isInterpreter
            }
        }

        let isInterpreter =
            wrappedInterpreter ||
            Self.isInterpreterName(canonicalBasename) ||
            Self.isInterpreterName(requestedBasename)
        let requiresTicket = isInterpreter || !matchesAllowlist(
            executableRealPath: realExec,
            arguments: arguments
        )

        return ValidatedCommandSpec(
            executableRealPath: realExec,
            basename: canonicalBasename,
            argv: [realExec] + arguments,
            isInterpreter: isInterpreter,
            requiresTicket: requiresTicket
        )
    }

    private func validateEnvWrappedTarget(
        arguments: [String],
        depth: Int
    ) throws -> ValidatedCommandSpec? {
        guard depth < Self.maxEnvWrapperDepth else {
            throw CommanderError.procCommandDenylist("Excessive nested env invocation.")
        }

        var optionsEnded = false
        for (index, token) in arguments.enumerated() {
            if !optionsEnded {
                if token == "--" {
                    optionsEnded = true
                    continue
                }
                if token == "-" || token == "-i" {
                    continue
                }
                if token.hasPrefix("-") {
                    throw CommanderError.procCommandDenylist("Disallowed env option '\(token)'.")
                }
            }
            if token.contains("=") {
                throw CommanderError.procCommandDenylist("Env variable assignment is forbidden.")
            }
            return try validateInternal(
                executable: token,
                arguments: Array(arguments[(index + 1)...]),
                depth: depth + 1
            )
        }
        return nil
    }

    private func matchesAllowlist(executableRealPath: String, arguments: [String]) -> Bool {
        allowlistRules.contains { rule in
            rule.executableRealPath == executableRealPath &&
                rule.allowedArgPrefixes.contains { arguments.starts(with: $0) }
        }
    }

    private static func enforceDenylist(basename: String, arguments: [String]) throws {
        if blockedBasenames.contains(basename) {
            throw CommanderError.procCommandDenylist()
        }
        if basename == "diskutil" {
            for arg in arguments {
                let lower = arg.lowercased()
                if lower.hasPrefix("erase") || lower.hasPrefix("partition") || lower.hasPrefix("apfs") {
                    throw CommanderError.procCommandDenylist()
                }
            }
        }
        if basename == "dd" {
            for arg in arguments {
                let lower = arg.lowercased()
                if lower.hasPrefix("of=") {
                    let target = collapseSlashes(String(lower.dropFirst(3)))
                    if target == "/dev" || target.hasPrefix("/dev/") || target.hasPrefix("/private/dev/") {
                        throw CommanderError.procCommandDenylist()
                    }
                }
            }
        }
    }

    private static func isInterpreterName(_ basename: String) -> Bool {
        interpreterBasenames.contains(basename) ||
            basename.hasPrefix("python") ||
            basename.hasPrefix("ruby") ||
            basename.hasPrefix("perl") ||
            basename.hasPrefix("node")
    }

    private static func resolveCanonicalExecutable(_ executable: String) throws -> String {
        if executable.contains("/") {
            if let resolved = canonicalizeVerifiedBinary(executable) {
                return resolved
            }
            throw ServiceError.invalidArgument(
                argument: "executable",
                reason: "Path '\(executable)' is not an executable regular file."
            )
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        for dir in executableLookupDirectories(home: home) {
            if let resolved = canonicalizeVerifiedBinary("\(dir)/\(executable)") {
                return resolved
            }
        }
        throw ServiceError.invalidArgument(
            argument: "executable",
            reason: "Executable '\(executable)' was not found in the tool or system folders."
        )
    }

    private static func canonicalizeVerifiedBinary(_ candidate: String) -> String? {
        guard let resolvedPtr = realpath(candidate, nil) else { return nil }
        defer { free(resolvedPtr) }
        let realPath = String(cString: resolvedPtr)

        var fileInfo = stat()
        guard stat(realPath, &fileInfo) == 0,
              (fileInfo.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              access(realPath, X_OK) == 0 else {
            return nil
        }
        return realPath
    }

    private static func extractBasename(_ path: String) -> String {
        guard let last = path.split(separator: "/").last else { return path.lowercased() }
        return String(last).lowercased()
    }

    private static func collapseSlashes(_ input: String) -> String {
        var result = ""
        var prevSlash = false
        for ch in input {
            if ch == "/" {
                if !prevSlash { result.append(ch) }
                prevSlash = true
            } else {
                result.append(ch)
                prevSlash = false
            }
        }
        return result
    }
}
