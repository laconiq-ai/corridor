import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import LaconiqCore

public struct ManagedProcessSnapshot: Codable, Equatable, Sendable {
    public let procSessionId: String
    public let ownerSessionId: String
    public let pid: Int32
    public let pgid: Int32
    public let executable: String
    public let arguments: [String]
    public let cwd: String
    public let isPTY: Bool
    public let isRunning: Bool
    public let exitCode: Int32?
    public let outputText: String
    public let nextOffset: UInt64
    public let droppedBytes: UInt64
}

public enum ProcessCommandResult<T: Equatable & Sendable>: Equatable, Sendable {
    case approvalRequired(ApprovalTicket)
    case executed(T)
}

private final class ManagedProcessEntry: @unchecked Sendable {
    let procSessionId: String
    let ownerSessionId: String
    let sequence: UInt64
    let pid: Int32
    let pgid: Int32
    let executable: String
    let arguments: [String]
    let cwd: String
    let isPTY: Bool
    let ringBuffer = PTYRingBuffer()
    let drainGroup = DispatchGroup()

    private let stateLock = NSLock()
    private var reaped = false
    private var exitCodeValue: Int32?
    private var ttlTimer: DispatchSourceTimer?

    private let writeLock = NSLock()
    private var writeFd: Int32

    init(
        procSessionId: String, ownerSessionId: String, sequence: UInt64,
        pid: Int32, pgid: Int32, executable: String, arguments: [String],
        cwd: String, isPTY: Bool, writeFd: Int32
    ) {
        self.procSessionId = procSessionId
        self.ownerSessionId = ownerSessionId
        self.sequence = sequence
        self.pid = pid
        self.pgid = pgid
        self.executable = executable
        self.arguments = arguments
        self.cwd = cwd
        self.isPTY = isPTY
        self.writeFd = writeFd
    }

    func installTimer(_ timer: DispatchSourceTimer) {
        var cancelImmediate = false
        stateLock.lock()
        if reaped { cancelImmediate = true } else { ttlTimer = timer }
        stateLock.unlock()
        if cancelImmediate { timer.cancel() }
    }

    func closeWriteFd() {
        writeLock.lock()
        if writeFd >= 0 {
            _ = close(writeFd)
            writeFd = -1
        }
        writeLock.unlock()
    }

    func writeInput(_ input: Data) throws {
        guard !input.isEmpty else { return }
        writeLock.lock()
        defer { writeLock.unlock() }
        guard writeFd >= 0 else {
            throw ServiceError.invalidArgument(argument: "proc_session_id", reason: "Process stdin is closed.")
        }
        try input.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var written = 0
            while written < rawBuf.count {
                let n = write(writeFd, base.advanced(by: written), rawBuf.count - written)
                if n > 0 {
                    written += n
                } else if n < 0 && errno == EINTR {
                    continue
                } else {
                    throw ServiceError.invalidArgument(argument: "input", reason: "Stdin write failed.")
                }
            }
        }
    }

    @discardableResult
    func reapNonBlocking() -> Bool {
        var timerToCancel: DispatchSourceTimer?
        var becameReaped = false
        stateLock.lock()
        if !reaped {
            var status: Int32 = 0
            let rc = waitpid(pid, &status, WNOHANG)
            if rc == pid {
                let sig = status & 0x7f
                exitCodeValue = (sig == 0) ? ((status >> 8) & 0xff) : (128 + sig)
                reaped = true
                becameReaped = true
                timerToCancel = ttlTimer
                ttlTimer = nil
            } else if rc < 0 && errno == ECHILD {
                exitCodeValue = exitCodeValue ?? -1
                reaped = true
                becameReaped = true
                timerToCancel = ttlTimer
                ttlTimer = nil
            }
        }
        let nowReaped = reaped
        stateLock.unlock()
        timerToCancel?.cancel()
        if becameReaped { closeWriteFd() }
        return nowReaped
    }

    func snapshot(cursorOffset: UInt64) -> ManagedProcessSnapshot {
        let finished = reapNonBlocking()
        if finished {
            _ = drainGroup.wait(timeout: .now() + .milliseconds(100))
        }
        let slice = ringBuffer.read(fromOffset: cursorOffset)
        stateLock.lock()
        let running = !reaped
        let code = exitCodeValue
        stateLock.unlock()
        return ManagedProcessSnapshot(
            procSessionId: procSessionId, ownerSessionId: ownerSessionId,
            pid: pid, pgid: pgid, executable: executable, arguments: arguments,
            cwd: cwd, isPTY: isPTY, isRunning: running, exitCode: code,
            outputText: String(decoding: slice.data, as: UTF8.self),
            nextOffset: slice.nextOffset, droppedBytes: slice.droppedBytes
        )
    }
}

/// Process-group supervisor using `openpty` + `posix_spawn`, `EnvScrubber`, and optional macOS
/// Seatbelt (`sandbox-exec`) filesystem confinement restricting child writes to `--allow-root` + temp
/// and blocking reads of credential stores (`~/.ssh`, `~/.aws`, `~/.gnupg`, `~/Library/Keychains`).
public final class ProcessSupervisor: @unchecked Sendable {
    public static let maxStdinWriteBytes = 65_536
    /// Longest a managed process may run: 8 hours, for builds, dev servers and test runs.
    public static let maxTTLSeconds: Double = 28_800.0
    /// Longest `proc_status` may wait for new output. The stdio server answers one request at a time,
    /// so a wait holds the connection; 10 s keeps other calls responsive and stays under client timeouts.
    public static let maxStatusWaitMilliseconds = 10_000
    /// Read-only system tools that macOS refuses to start inside a sandbox because they are setuid.
    /// They run directly (never through a shell) without the sandbox wrapper, and only with arguments
    /// that `isAllowedUnsandboxedPsArguments` accepts, so they cannot show other processes' environments.
    public static let unsandboxedReadOnlyTools: Set<String> = ["/bin/ps"]

    /// `ps -o` / `-O` keywords allowed outside the sandbox: every macOS keyword except `args`, which
    /// prints each program's full command line (where tokens can sit) even with `-c`.
    public static let safePsKeywords: Set<String> = [
        "%cpu", "%mem", "acflag", "acflg", "blocked", "comm", "command", "cpu", "cputime", "etime", "f",
        "flags", "gid", "group", "inblk", "inblock", "jobc", "ktrace", "ktracep", "lim", "login", "logname",
        "lstart", "majflt", "minflt", "msgrcv", "msgsnd", "ni", "nice", "nivcsw", "nsignals", "nsigs",
        "nswap", "nvcsw", "nwchan", "oublk", "oublock", "p_ru", "paddr", "pagein", "pcpu", "pending", "pgid",
        "pid", "pmem", "ppid", "pri", "prsna", "pstime", "putime", "re", "rgid", "rgroup", "rss", "ruid",
        "ruser", "sess", "sig", "sigmask", "sl", "start", "stat", "state", "stime", "svgid", "svuid", "tdev",
        "time", "tpgid", "tsess", "tsiz", "tt", "tty", "ucomm", "uid", "upr", "user", "usrpri", "utime",
        "vsize", "vsz", "wchan", "wq", "wqb", "wql", "wqr", "xstat"
    ]

    /// Arguments actually given to unsandboxed `/bin/ps`. `-c` comes first so the `command` column of
    /// every output format shows only the program name, never its arguments.
    public static func unsandboxedPsArguments(_ args: [String]) -> [String] {
        ["-c"] + args
    }

    /// A `-o` / `-O` value: comma-separated keywords, each optionally renamed with `=header`.
    /// macOS ends a header at the next comma, so every keyword in the list is checked.
    static func isSafePsKeywordList(_ value: Substring) -> Bool {
        let tokens = value.split(separator: ",", omittingEmptySubsequences: false)
        return !tokens.isEmpty && tokens.allSatisfy { token in
            let keyword = token.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
            return safePsKeywords.contains(String(keyword))
        }
    }

    /// Accepts dash-style `ps` flags that list processes, and rejects anything that can print
    /// environment variables (`-e`, `-E`, BSD-style `e`), read other files (`-M`, `-N`) or ask for
    /// the `args` keyword. Callers run the result with `unsandboxedPsArguments`, which adds `-c`.
    public static func isAllowedUnsandboxedPsArguments(_ args: [String]) -> Bool {
        let plainFlags: Set<Character> = ["A", "a", "C", "c", "d", "f", "h", "j", "L", "l", "m", "r", "S", "T", "v", "w", "X", "x"]
        let valueFlags: Set<Character> = ["o", "O", "p", "U", "G", "g", "t", "u"]
        func isSafeValue(_ value: Substring) -> Bool {
            !value.isEmpty && !value.hasPrefix("-")
                && value.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || ",=%_-:.".contains($0)) }
        }
        let keywordFlags: Set<Character> = ["o", "O"]
        func isSafeFlagValue(for flag: Character, _ value: Substring) -> Bool {
            isSafeValue(value) && (!keywordFlags.contains(flag) || isSafePsKeywordList(value))
        }
        var pendingFlag: Character?
        for arg in args {
            if let flag = pendingFlag {
                guard isSafeFlagValue(for: flag, Substring(arg)) else { return false }
                pendingFlag = nil
                continue
            }
            guard arg.hasPrefix("-"), arg.count > 1 else { return false }
            let flags = arg.dropFirst()
            var index = flags.startIndex
            while index < flags.endIndex {
                let flag = flags[index]
                if plainFlags.contains(flag) {
                    index = flags.index(after: index)
                    continue
                }
                guard valueFlags.contains(flag) else { return false }
                let rest = flags[flags.index(after: index)...]
                if rest.isEmpty {
                    pendingFlag = flag
                } else if !isSafeFlagValue(for: flag, rest) {
                    return false
                }
                break
            }
        }
        return pendingFlag == nil
    }

    public let maxConcurrent: Int
    public let sandboxMode: ProcessSandboxMode
    public let autoApproveScopedProc: Bool
    public let isolatedScratchDirectory: String
    /// Private, persistent cache folder for package managers and compilers run by agents. Build tools
    /// are pointed here (XDG_CACHE_HOME, npm, pip, cargo, go, gradle...) so the user's own shared caches,
    /// which their tools later run code from, stay closed to agents.
    public let agentCacheDirectory: String

    private let jail: PathJail
    private let policyGate: CommandPolicyGate
    private let approvalStore: ApprovalStoreProtocol
    private let permissionLedger: PermissionGrantLedger?
    private let lock = NSLock()
    private let timerQueue = DispatchQueue(label: "com.laconiq.corridor.proc.ttl")
    private var entries: [String: ManagedProcessEntry] = [:]
    private var nextSequence: UInt64 = 0

    public init(
        jail: PathJail,
        policyGate: CommandPolicyGate = CommandPolicyGate(),
        approvalStore: ApprovalStoreProtocol,
        maxConcurrent: Int = 8,
        sandboxMode: ProcessSandboxMode = .disabled,
        autoApproveScopedProc: Bool = false,
        permissionLedger: PermissionGrantLedger? = nil,
        agentCacheDirectory: String? = nil
    ) {
        self.jail = jail
        self.policyGate = policyGate
        self.approvalStore = approvalStore
        self.maxConcurrent = max(1, maxConcurrent)
        self.sandboxMode = sandboxMode
        self.autoApproveScopedProc = autoApproveScopedProc
        self.permissionLedger = permissionLedger

        let rawScratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("laconiq-proc-scratch-\(UUID().uuidString.lowercased())", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: rawScratch,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        _ = chmod(rawScratch.path, mode_t(0o700))
        // realpath keeps the /private prefix that the sandbox matches on (resolvingSymlinksInPath drops it).
        self.isolatedScratchDirectory = Self.realPath(rawScratch.path)

        let cacheURL = URL(fileURLWithPath: agentCacheDirectory ?? Self.defaultAgentCacheDirectory(), isDirectory: true)
        try? FileManager.default.createDirectory(
            at: cacheURL,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        _ = chmod(cacheURL.path, mode_t(0o700))
        self.agentCacheDirectory = Self.realPath(cacheURL.path)
    }

    deinit {
        lock.lock()
        let allEntries = Array(entries.values)
        lock.unlock()
        for entry in allEntries where !entry.reapNonBlocking() {
            entry.closeWriteFd()
            _ = kill(-entry.pgid, SIGKILL)
            _ = entry.reapNonBlocking()
        }
        try? FileManager.default.removeItem(atPath: isolatedScratchDirectory)
    }

    public func startProcess(
        executable: String,
        arguments: [String] = [],
        cwd: String = ".",
        extraEnv: [String: String] = [:],
        usePTY: Bool = false,
        ttlSeconds: Double = 300.0,
        sessionId: String = "default",
        approvalTicketId: String? = nil
    ) throws -> ProcessCommandResult<ManagedProcessSnapshot> {
        let resolvedCwd = try jail.resolveExisting(cwd, allowDirectory: true)
        guard resolvedCwd.isDirectory else {
            throw ServiceError.invalidArgument(argument: "cwd", reason: "Working directory must be an existing directory.")
        }
        let spec = try policyGate.validate(executable: executable, arguments: arguments)

        if activeRunningCount() >= maxConcurrent { throw CommanderError.procLimitExceeded() }

        let coveredByCommandGrant = try permissionLedger?.hasActiveCommandGrant(
            executableRealPath: spec.executableRealPath, arguments: arguments
        ) ?? false

        if spec.requiresTicket && !autoApproveScopedProc && !coveredByCommandGrant {
            let decision = try CommanderTicketGate.evaluateOrCreateTicket(
                store: approvalStore, action: "proc_start", targetKey: spec.executableRealPath, role: "Process",
                arguments: ["argv": arguments.joined(separator: "\u{001F}"), "cwd": resolvedCwd.realPath, "pty": String(usePTY)],
                sessionId: sessionId, providedTicketId: approvalTicketId
            )
            if case .pendingTicket(let ticket) = decision { return .approvalRequired(ticket) }
        }

        if activeRunningCount() >= maxConcurrent {
            throw CommanderError.procLimitExceeded()
        }

        var scrubbedEnv = EnvScrubber.buildCleanEnvironment(
            hostEnv: ProcessInfo.processInfo.environment,
            extraEnv: extraEnv
        )
        if extraEnv["TMPDIR"] == nil && !isolatedScratchDirectory.isEmpty {
            scrubbedEnv["TMPDIR"] = isolatedScratchDirectory
        }
        for (key, value) in Self.agentCacheEnvironment(cacheRoot: agentCacheDirectory) where extraEnv[key] == nil {
            scrubbedEnv[key] = value
        }
        let launchSpec = try resolveSandboxWrappedCommand(
            executablePath: spec.executableRealPath,
            arguments: arguments
        )
        let spawned = try Self.spawnProcessGroup(
            executablePath: launchSpec.executablePath,
            arguments: launchSpec.arguments,
            cwdPath: resolvedCwd.realPath,
            environment: scrubbedEnv,
            usePTY: usePTY
        )

        let procId = "proc_\(UUID().uuidString.lowercased())"
        lock.lock()
        nextSequence &+= 1
        let seq = nextSequence
        let entry = ManagedProcessEntry(
            procSessionId: procId, ownerSessionId: sessionId, sequence: seq,
            pid: spawned.pid, pgid: spawned.pid, executable: spec.executableRealPath,
            arguments: arguments, cwd: resolvedCwd.realPath, isPTY: usePTY, writeFd: spawned.writeFd
        )
        entry.drainGroup.enter()
        entries[procId] = entry
        lock.unlock()

        startReaderThread(entry: entry, readFd: spawned.readFd)
        scheduleWatchdog(entry: entry, ttlSeconds: min(max(1.0, ttlSeconds), Self.maxTTLSeconds))
        return .executed(entry.snapshot(cursorOffset: 0))
    }

    public func writeStdin(
        procSessionId: String,
        input: Data,
        sessionId: String = "default",
        approvalTicketId: String? = nil
    ) throws -> ProcessCommandResult<ManagedProcessSnapshot> {
        guard input.count <= Self.maxStdinWriteBytes else {
            throw CommanderError.resourceCapExceeded("proc_stdin exceeds 64 KiB write limit.")
        }
        let entry = try requireOwnedEntry(procSessionId: procSessionId, sessionId: sessionId)
        guard !entry.reapNonBlocking() else {
            throw ServiceError.invalidArgument(argument: "proc_session_id", reason: "Process is no longer running.")
        }

        if !autoApproveScopedProc {
            let decision = try CommanderTicketGate.evaluateOrCreateTicket(
                store: approvalStore,
                action: "proc_stdin",
                targetKey: procSessionId,
                role: "Process",
                arguments: ["stdin_sha256": DigestEngine.sha256(input.base64EncodedString())],
                sessionId: sessionId,
                providedTicketId: approvalTicketId
            )
            if case .pendingTicket(let ticket) = decision {
                return .approvalRequired(ticket)
            }
        }

        try entry.writeInput(input)
        return .executed(entry.snapshot(cursorOffset: 0))
    }

    public func getStatus(
        procSessionId: String,
        cursorOffset: UInt64 = 0,
        sessionId: String = "default",
        waitMilliseconds: Int = 0
    ) throws -> ManagedProcessSnapshot {
        let entry = try requireOwnedEntry(procSessionId: procSessionId, sessionId: sessionId)
        let waitMs = min(max(0, waitMilliseconds), Self.maxStatusWaitMilliseconds)
        if waitMs > 0 {
            // Return as soon as there is output past the cursor or the process has ended.
            let deadline = Date().addingTimeInterval(Double(waitMs) / 1000.0)
            while Date() < deadline {
                if entry.reapNonBlocking() { break }
                if entry.ringBuffer.read(fromOffset: cursorOffset).nextOffset > cursorOffset { break }
                usleep(50_000)
            }
        }
        return entry.snapshot(cursorOffset: cursorOffset)
    }

    public func listProcesses(sessionId: String = "default") -> [ManagedProcessSnapshot] {
        lock.lock()
        let owned = entries.values.filter { $0.ownerSessionId == sessionId }.sorted { $0.sequence < $1.sequence }
        lock.unlock()
        return owned.map { $0.snapshot(cursorOffset: 0) }
    }

    public func killProcess(procSessionId: String, sessionId: String = "default") throws -> ManagedProcessSnapshot {
        let entry = try requireOwnedEntry(procSessionId: procSessionId, sessionId: sessionId)
        terminateEntries([entry])
        return entry.snapshot(cursorOffset: 0)
    }

    public func terminateAllForSession(sessionId: String) {
        lock.lock()
        let owned = entries.values.filter { $0.ownerSessionId == sessionId }
        lock.unlock()
        terminateEntries(owned)
    }

    public static func isHostProcessAlreadySandboxed() -> Bool {
        #if os(macOS)
        typealias SandboxCheckFn = @convention(c) (pid_t, UnsafePointer<CChar>?, Int32) -> Int32
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        guard let sym = dlsym(rtldDefault, "sandbox_check") else { return false }
        let checkFn = unsafeBitCast(sym, to: SandboxCheckFn.self)
        return checkFn(getpid(), nil, 0) != 0
        #else
        return false
        #endif
    }

    /// realpath(3), falling back to the input. Unlike URL.resolvingSymlinksInPath it keeps /private.
    public static func realPath(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return path }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// Default agent cache folder: ~/Library/Caches/ai.laconiq.corridor.agent-cache.
    public static func defaultAgentCacheDirectory() -> String {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches/ai.laconiq.corridor.agent-cache", isDirectory: true).path
    }

    /// Environment that sends package manager and compiler caches into the agent cache folder.
    public static func agentCacheEnvironment(cacheRoot: String) -> [String: String] {
        [
            "XDG_CACHE_HOME": "\(cacheRoot)/xdg",
            "CLANG_MODULE_CACHE_PATH": "\(cacheRoot)/clang-modules",
            "npm_config_cache": "\(cacheRoot)/npm",
            "YARN_CACHE_FOLDER": "\(cacheRoot)/yarn",
            "npm_config_store_dir": "\(cacheRoot)/pnpm-store",
            "BUN_INSTALL_CACHE_DIR": "\(cacheRoot)/bun",
            "PIP_CACHE_DIR": "\(cacheRoot)/pip",
            "UV_CACHE_DIR": "\(cacheRoot)/uv",
            "GOCACHE": "\(cacheRoot)/go-build",
            "GOMODCACHE": "\(cacheRoot)/go-mod",
            "CARGO_HOME": "\(cacheRoot)/cargo",
            "GRADLE_USER_HOME": "\(cacheRoot)/gradle",
            "HOMEBREW_CACHE": "\(cacheRoot)/homebrew",
            "DENO_DIR": "\(cacheRoot)/deno"
        ]
    }

    /// The per-user temporary folder (DARWIN_USER_TEMP_DIR) as a real /private path, or nil.
    public static func darwinUserTempDirectory() -> String? {
        #if os(macOS)
        let len = confstr(_CS_DARWIN_USER_TEMP_DIR, nil, 0)
        guard len > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: len)
        guard confstr(_CS_DARWIN_USER_TEMP_DIR, &buf, len) > 0 else { return nil }
        let dir = String(cString: buf)
        guard !dir.isEmpty else { return nil }
        var real = realPath(dir)
        while real.count > 1 && real.hasSuffix("/") { real.removeLast() }
        return real
        #else
        return nil
        #endif
    }

    static func regexEscape(_ raw: String) -> String {
        var out = ""
        for ch in raw {
            if "\\^$.|?*+()[]{}\"#".contains(ch) { out.append("\\") }
            out.append(ch)
        }
        return out
    }

    /// Sign-in files and private app data under the home folder that child commands may neither
    /// read nor write. CLIs that need these sign-ins (gh, docker push, npm publish, the Codex,
    /// Claude and Gemini CLIs) do not work through Corridor commands.
    public static let deniedHomeSecretPaths: [String] = [
        ".ssh", ".aws", ".gnupg", ".kube", ".laconiq/corridor", "Library/Keychains",
        ".config/gh", ".netrc", ".git-credentials", ".docker",
        ".codex", ".claude.json", ".claude", ".gemini",
        ".npmrc", ".pypirc", ".config/gcloud", ".azure",
        ".zsh_history", ".bash_history", ".local/share/fish",
        "Library/Cookies", "Library/Application Support/Google/Chrome",
        "Library/Application Support/Firefox", "Library/Safari", "Library/Containers/com.apple.Safari",
        "Library/Messages", "Library/Mail"
    ]

    /// Every path Seatbelt may see for a secret path: the path itself, each hop of a symlink chain
    /// (also when the target is missing or not mounted yet), and the fully resolved path.
    /// realPath for a path whose last folders may not exist yet: resolves the longest existing
    /// part (following symlinked parents) and appends the rest.
    public static func resolvedPathAllowingMissing(_ path: String) -> String {
        return resolvedPathAllowingMissing(path, depth: 0)
    }

    private static func resolvedPathAllowingMissing(_ path: String, depth: Int) -> String {
        var head = path
        var tail: [String] = []
        while head != "/" && !head.isEmpty {
            let isLink = (try? FileManager.default.destinationOfSymbolicLink(atPath: head)) != nil
            if isLink || FileManager.default.fileExists(atPath: head) { break }
            tail.insert((head as NSString).lastPathComponent, at: 0)
            head = (head as NSString).deletingLastPathComponent
        }
        if head.isEmpty { head = "/" }
        // A dangling link: carry on from its target, so a folder created there later is still covered.
        if depth < 32, !FileManager.default.fileExists(atPath: head),
           let dest = try? FileManager.default.destinationOfSymbolicLink(atPath: head) {
            let target = dest.hasPrefix("/")
                ? dest
                : ((head as NSString).deletingLastPathComponent as NSString).appendingPathComponent(dest)
            let rest = tail.isEmpty ? target : (target as NSString).appendingPathComponent(tail.joined(separator: "/"))
            return resolvedPathAllowingMissing(rest, depth: depth + 1)
        }
        // The existing part is fully resolved, so ".." in the missing part can be applied to it directly.
        var resolved = realPath(head)
        for part in tail {
            if part.isEmpty || part == "." { continue }
            if part == ".." {
                resolved = (resolved as NSString).deletingLastPathComponent
                continue
            }
            resolved = (resolved as NSString).appendingPathComponent(part)
        }
        return resolved
    }

    public static func secretPathCandidates(_ path: String) -> [String] {
        var out = [path]
        var current = path
        for _ in 0..<32 {
            guard let dest = try? FileManager.default.destinationOfSymbolicLink(atPath: current) else { break }
            let absolute = dest.hasPrefix("/")
                ? dest
                : ((current as NSString).deletingLastPathComponent as NSString).appendingPathComponent(dest)
            let parent = resolvedPathAllowingMissing((absolute as NSString).deletingLastPathComponent)
            current = (parent as NSString).appendingPathComponent((absolute as NSString).lastPathComponent)
            if !out.contains(current) { out.append(current) }
        }
        for resolved in [realPath(path), resolvedPathAllowingMissing(path)] where !out.contains(resolved) {
            out.append(resolved)
        }
        return out
    }

    /// `home` replaces the real home folder only so tests can check the profile against a fake one.
    public func buildSeatbeltProfile(home: String? = nil) -> String {
        var allowedWritePaths = Set<String>()
        for root in jail.canonicalRoots {
            allowedWritePaths.insert(root)
        }
        if !isolatedScratchDirectory.isEmpty {
            allowedWritePaths.insert(isolatedScratchDirectory)
        }

        if !agentCacheDirectory.isEmpty {
            allowedWritePaths.insert(agentCacheDirectory)
        }
        // Xcode's build service ignores TMPDIR: it saves files through TemporaryItems and makes
        // TemporaryDirectory.* folders in the per-user temp folder. Only those two shapes are opened.
        let userTemp = Self.darwinUserTempDirectory()
        if let userTemp {
            allowedWritePaths.insert(userTemp + "/TemporaryItems")
        }

        let homeCanonical = Self.realPath(home ?? FileManager.default.homeDirectoryForCurrentUser.path)
        let corridorStore = Self.realPath(CorridorIdentity.storageDirectoryURL().path)
        // The 1.3.0 location under /tmp may still hold state from before the upgrade.
        let legacyStore = "/private" + CorridorIdentity.legacyStorageDirectoryURL().path
        var deniedDirs: [String] = []
        for path in Self.deniedHomeSecretPaths.map({ "\(homeCanonical)/\($0)" }) + [corridorStore, legacyStore] {
            // A secret path may be a symlink (for example ~/.ssh kept on another disk). Seatbelt checks the
            // resolved path, so the real target is denied too.
            for candidate in Self.secretPathCandidates(path) where !deniedDirs.contains(candidate) {
                deniedDirs.append(candidate)
            }
        }

        func escapeSBPL(_ raw: String) -> String {
            raw
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
        }

        var lines: [String] = [
            "(version 1)",
            "(allow default)",
            "(deny file-write*)",
            "(allow file-write*",
            "  (literal \"/dev/null\")",
            "  (literal \"/dev/zero\")",
            "  (literal \"/dev/tty\")",
            "  (literal \"/dev/ptmx\")",
            "  (regex #\"^/dev/ttys[0-9]+$\")"
        ]
        for path in allowedWritePaths.sorted() {
            lines.append("  (subpath \"\(escapeSBPL(path))\")")
        }
        if let userTemp {
            let pattern = "^" + Self.regexEscape(userTemp) + "/TemporaryDirectory[.][^/]+(/|$)"
            lines.append("  (regex #\"\(escapeSBPL(pattern))\")")
        }
        lines.append(")")
        lines.append("(deny file-read* file-write*")
        for secretDir in deniedDirs {
            lines.append("  (subpath \"\(escapeSBPL(secretDir))\")")
        }
        lines.append(")")
        return lines.joined(separator: "\n")
    }

    /// /bin/ps is setuid root, so a run that does not go through sandbox-exec (sandbox off, or not
    /// available) gets the same checks as the unsandboxed path: approved options get -c, others are refused.
    public static func unwrappedLaunch(
        executablePath: String,
        arguments: [String]
    ) throws -> (executablePath: String, arguments: [String]) {
        #if os(macOS)
        guard unsandboxedReadOnlyTools.contains(executablePath) else {
            return (executablePath, arguments)
        }
        guard isAllowedUnsandboxedPsArguments(arguments) else {
            throw CommanderError.procCommandDenylist(
                "These ps options are not allowed. Use -a, -x, -o or -O with plain column names (not args, -e or -E)."
            )
        }
        return (executablePath, unsandboxedPsArguments(arguments))
        #else
        return (executablePath, arguments)
        #endif
    }

    private func resolveSandboxWrappedCommand(
        executablePath: String,
        arguments: [String]
    ) throws -> (executablePath: String, arguments: [String]) {
        guard sandboxMode != .disabled else {
            return try Self.unwrappedLaunch(executablePath: executablePath, arguments: arguments)
        }
        #if os(macOS)
        // /bin/ps is setuid and cannot start under sandbox-exec, so it never goes there: approved
        // options run with -c, anything else is refused with a clear message.
        if Self.unsandboxedReadOnlyTools.contains(executablePath) {
            return try Self.unwrappedLaunch(executablePath: executablePath, arguments: arguments)
        }
        #endif
        #if os(macOS)
        let sandboxExecPath = "/usr/bin/sandbox-exec"
        let hasSandboxExec = FileManager.default.isExecutableFile(atPath: sandboxExecPath)
        let alreadySandboxed = Self.isHostProcessAlreadySandboxed()

        if sandboxMode == .strict {
            guard hasSandboxExec else {
                throw CommanderError.platformUnsupported("sandbox-exec (/usr/bin/sandbox-exec missing)")
            }
            if alreadySandboxed {
                throw CommanderError.procCommandDenylist(
                    "Strict process sandboxing (--sandbox-proc) cannot nest inside an already-sandboxed parent process."
                )
            }
        } else if !hasSandboxExec || alreadySandboxed {
            return try Self.unwrappedLaunch(executablePath: executablePath, arguments: arguments)
        }

        let sbpl = buildSeatbeltProfile()
        return (sandboxExecPath, ["-p", sbpl, executablePath] + arguments)
        #else
        if sandboxMode == .strict {
            throw CommanderError.platformUnsupported("sandbox-exec")
        }
        return (executablePath, arguments)
        #endif
    }

    private func activeRunningCount() -> Int {
        lock.lock()
        let all = Array(entries.values)
        lock.unlock()
        var running = 0
        for item in all where !item.reapNonBlocking() {
            running += 1
        }
        return running
    }

    private func requireOwnedEntry(procSessionId: String, sessionId: String) throws -> ManagedProcessEntry {
        lock.lock()
        let found = entries[procSessionId]
        lock.unlock()
        guard let entry = found, entry.ownerSessionId == sessionId else {
            throw ServiceError.invalidArgument(argument: "proc_session_id", reason: "Managed process not found in current session.")
        }
        return entry
    }

    private func terminateEntries(_ targets: [ManagedProcessEntry]) {
        let alive = targets.filter { !$0.reapNonBlocking() }
        guard !alive.isEmpty else { return }
        for entry in alive {
            entry.closeWriteFd()
            _ = kill(-entry.pgid, SIGTERM)
        }
        let deadline = Date().addingTimeInterval(0.25)
        while Date() < deadline {
            if alive.allSatisfy({ $0.reapNonBlocking() }) { return }
            usleep(15_000)
        }
        for entry in alive where !entry.reapNonBlocking() {
            _ = kill(-entry.pgid, SIGKILL)
            _ = waitpid(entry.pid, nil, WNOHANG)
            _ = entry.reapNonBlocking()
        }
    }

    private func startReaderThread(entry: ManagedProcessEntry, readFd: Int32) {
        DispatchQueue.global(qos: .utility).async {
            var buf = [UInt8](repeating: 0, count: 16_384)
            while true {
                let n = buf.withUnsafeMutableBytes { raw -> Int in
                    guard let ptr = raw.baseAddress else { return -1 }
                    return read(readFd, ptr, raw.count)
                }
                if n > 0 {
                    entry.ringBuffer.append(Data(buf.prefix(n)))
                } else if n < 0 && errno == EINTR {
                    continue
                } else {
                    break
                }
            }
            _ = close(readFd)
            _ = entry.reapNonBlocking()
            entry.drainGroup.leave()
        }
    }

    private func scheduleWatchdog(entry: ManagedProcessEntry, ttlSeconds: Double) {
        let timer = DispatchSource.makeTimerSource(queue: timerQueue)
        timer.schedule(deadline: .now() + ttlSeconds)
        timer.setEventHandler { [weak self] in
            self?.terminateEntries([entry])
        }
        entry.installTimer(timer)
        timer.resume()
    }

    private static func spawnProcessGroup(
        executablePath: String,
        arguments: [String],
        cwdPath: String,
        environment: [String: String],
        usePTY: Bool
    ) throws -> (pid: Int32, readFd: Int32, writeFd: Int32) {
        var fileActions: posix_spawn_file_actions_t? = nil
        var attr: posix_spawnattr_t? = nil
        posix_spawn_file_actions_init(&fileActions)
        posix_spawnattr_init(&attr)
        defer {
            posix_spawn_file_actions_destroy(&fileActions)
            posix_spawnattr_destroy(&attr)
        }

        #if canImport(Darwin)
        let flags = Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT)
        posix_spawnattr_setflags(&attr, flags)
        posix_spawnattr_setpgroup(&attr, 0)
        _ = posix_spawn_file_actions_addchdir_np(&fileActions, cwdPath)
        #else
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETPGROUP))
        posix_spawnattr_setpgroup(&attr, 0)
        #endif

        var parentReadFd: Int32 = -1
        var parentWriteFd: Int32 = -1
        var childCloseFds: [Int32] = []

        if usePTY {
            var masterFd: Int32 = -1
            var slaveFd: Int32 = -1
            var ws = winsize(ws_row: 40, ws_col: 120, ws_xpixel: 0, ws_ypixel: 0)
            guard openpty(&masterFd, &slaveFd, nil, nil, &ws) == 0 else {
                throw ServiceError.invalidArgument(argument: "pty", reason: "Failed allocating PTY pair.")
            }
            _ = fcntl(masterFd, F_SETFD, FD_CLOEXEC)
            _ = fcntl(slaveFd, F_SETFD, FD_CLOEXEC)
            let dupWrite = dup(masterFd)
            guard dupWrite >= 0 else {
                _ = close(masterFd); _ = close(slaveFd)
                throw ServiceError.invalidArgument(argument: "pty", reason: "Failed duplicating PTY master descriptor.")
            }
            _ = fcntl(dupWrite, F_SETFD, FD_CLOEXEC)
            posix_spawn_file_actions_adddup2(&fileActions, slaveFd, STDIN_FILENO)
            posix_spawn_file_actions_adddup2(&fileActions, slaveFd, STDOUT_FILENO)
            posix_spawn_file_actions_adddup2(&fileActions, slaveFd, STDERR_FILENO)
            parentReadFd = masterFd
            parentWriteFd = dupWrite
            childCloseFds = [slaveFd]
        } else {
            var inPipe: [Int32] = [-1, -1]
            var outPipe: [Int32] = [-1, -1]
            guard pipe(&inPipe) == 0 else {
                throw ServiceError.invalidArgument(argument: "executable", reason: "Failed creating stdin pipe.")
            }
            guard pipe(&outPipe) == 0 else {
                _ = close(inPipe[0]); _ = close(inPipe[1])
                throw ServiceError.invalidArgument(argument: "executable", reason: "Failed creating stdout pipe.")
            }
            for fd in inPipe + outPipe { _ = fcntl(fd, F_SETFD, FD_CLOEXEC) }
            posix_spawn_file_actions_adddup2(&fileActions, inPipe[0], STDIN_FILENO)
            posix_spawn_file_actions_adddup2(&fileActions, outPipe[1], STDOUT_FILENO)
            posix_spawn_file_actions_adddup2(&fileActions, outPipe[1], STDERR_FILENO)
            parentWriteFd = inPipe[1]
            parentReadFd = outPipe[0]
            childCloseFds = [inPipe[0], outPipe[1]]
        }

        let argvStrings = [executablePath] + arguments
        let envStrings = environment.map { "\($0.key)=\($0.value)" }
        let cArgv = argvStrings.map { strdup($0) } + [nil]
        let cEnvp = envStrings.map { strdup($0) } + [nil]
        defer {
            for ptr in cArgv where ptr != nil { free(ptr) }
            for ptr in cEnvp where ptr != nil { free(ptr) }
        }

        var spawnedPid: pid_t = 0
        let rc = posix_spawn(&spawnedPid, executablePath, &fileActions, &attr, cArgv, cEnvp)
        for fd in childCloseFds where fd >= 0 { _ = close(fd) }
        guard rc == 0 else {
            if parentReadFd >= 0 { _ = close(parentReadFd) }
            if parentWriteFd >= 0 { _ = close(parentWriteFd) }
            throw ServiceError.invalidArgument(argument: "executable", reason: "posix_spawn failed with code \(rc).")
        }
        return (pid: spawnedPid, readFd: parentReadFd, writeFd: parentWriteFd)
    }
}
