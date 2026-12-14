import Foundation
#if canImport(Darwin)
import Darwin
#endif
import LaconiqCore
import LaconiqCommander

/// Folder access (1.3.1): tool PATH, private agent cache, real paths, 8 hour runs, status wait, ps.
public func registerFolderAccessTests(_ runner: TestRunner) {
    runner.run("EnvScrubber.toolSearchPath puts existing tool folders before the system folders") {
        let all = EnvScrubber.toolSearchPath(home: "/Users/test", isDirectory: { _ in true })
        try checkEqual(all, "/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/Users/test/.local/bin:" + EnvScrubber.defaultSafePath)
        let none = EnvScrubber.toolSearchPath(home: "/Users/test", isDirectory: { _ in false })
        try checkEqual(none, EnvScrubber.defaultSafePath)
        let relativeHome = EnvScrubber.toolSearchPath(home: "relative", isDirectory: { _ in true })
        try check(!relativeHome.contains("relative"), "A relative HOME must never land on PATH")
        let some = EnvScrubber.toolSearchPath(home: "/Users/test", isDirectory: { $0 == "/usr/local/bin" })
        try checkEqual(some, "/usr/local/bin:" + EnvScrubber.defaultSafePath)
    }

    runner.run("EnvScrubber clean environment uses the tool PATH and every entry is absolute") {
        let env = EnvScrubber.buildCleanEnvironment(hostEnv: ["HOME": "/Users/test", "PATH": "/evil:.", "GITHUB_TOKEN": "x"])
        let path = env["PATH"] ?? ""
        try check(path.hasSuffix(EnvScrubber.defaultSafePath))
        try check(!path.contains("/evil"), "Host PATH must not leak in")
        try check(path.split(separator: ":").allSatisfy { $0.hasPrefix("/") }, "PATH entries must be absolute")
        try check(env["GITHUB_TOKEN"] == nil)
        try checkEqual(env["HOME"], "/Users/test")
    }

    runner.run("ProcessSupervisor allows 8 hour runs and caps status waits") {
        try checkEqual(ProcessSupervisor.maxTTLSeconds, 28_800.0)
        try checkEqual(ProcessSupervisor.maxStatusWaitMilliseconds, 10_000)
        try check(ProcessSupervisor.unsandboxedReadOnlyTools == ["/bin/ps"], "Only /bin/ps may skip the sandbox")
    }

    runner.run("ps may skip the sandbox only with flags that cannot show environments") {
        let allowed: [[String]] = [
            [], ["-A"], ["-axww"], ["-p", "123", "-o", "pid="], ["-ax", "-o", "pid,ppid,%cpu,command"],
            ["-opid,etime"], ["-U", "hari"], ["-p123"], ["-o", "pid=,comm="], ["-axO", "rss"], ["-axl"],
            ["-axo", "pid,comm"]
        ]
        for args in allowed {
            try check(ProcessSupervisor.isAllowedUnsandboxedPsArguments(args), "should allow \(args)")
        }
        let denied: [[String]] = [
            ["-E"], ["-e"], ["-axe"], ["-Eax"], ["aux"], ["eww"], ["-p"], ["-o", "pid;rm"], ["-M", "core"],
            ["-N", "kernel"], ["-o", ""], ["--"], ["-"], ["-x", "e"], ["-o", "pid\ncommand"],
            ["-o", "-e"], ["-p", "-E"], ["-U", "-Ax"],
            ["-o", "args"], ["-oargs"], ["-ax", "-o", "pid,args"], ["-o", "pid=x,args"], ["-O", "args"],
            ["-o", "pid,,comm"], ["-o", "pid,nosuchkeyword"], ["-o", "=x"]
        ]
        for args in denied {
            try check(!ProcessSupervisor.isAllowedUnsandboxedPsArguments(args), "should deny \(args)")
        }
    }

    runner.run("Unsandboxed ps always gets -c so command lines show only program names") {
        try checkEqual(ProcessSupervisor.unsandboxedPsArguments([]), ["-c"])
        try checkEqual(ProcessSupervisor.unsandboxedPsArguments(["-axww"]), ["-c", "-axww"])
        try check(!ProcessSupervisor.safePsKeywords.contains("args"), "args prints full command lines")
        try check(ProcessSupervisor.safePsKeywords.isSuperset(of: ["pid", "ppid", "comm", "command", "%cpu", "rss", "etime", "user"]))
    }

    runner.run("Bare command names also resolve from ~/.local/bin, after Homebrew and before the system folders") {
        try checkEqual(CommandPolicyGate.executableLookupDirectories(home: "/Users/test"),
                       ["/opt/homebrew/bin", "/usr/local/bin", "/Users/test/.local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"])
        try checkEqual(CommandPolicyGate.executableLookupDirectories(home: "relative"),
                       ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"])
    }

    runner.run("Seatbelt blocks reading every sign-in file and private app folder, and still allows other files") {
        #if os(macOS)
        try withTempDir { dir in
            let fm = FileManager.default
            let fakeHome = ProcessSupervisor.realPath(dir.appendingPathComponent("home", isDirectory: true).path)
            try fm.createDirectory(atPath: fakeHome, withIntermediateDirectories: true)
            let realHome = ProcessSupervisor.realPath(fakeHome)
            // Each blocked path gets a dummy file: the path itself for files, a file inside it for folders.
            let fileNames: Set<String> = [".netrc", ".git-credentials", ".npmrc", ".pypirc", ".zsh_history", ".bash_history"]
            var dummyFiles: [String] = []
            for rel in ProcessSupervisor.deniedHomeSecretPaths {
                let full = realHome + "/" + rel
                let isFile = rel.hasSuffix(".json") || fileNames.contains(rel)
                let file = isFile ? full : full + "/dummy.txt"
                try fm.createDirectory(atPath: (file as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
                try "dummy".write(toFile: file, atomically: true, encoding: .utf8)
                dummyFiles.append(file)
            }
            let notes = realHome + "/notes"
            try fm.createDirectory(atPath: notes, withIntermediateDirectories: true)
            let control = notes + "/ok.txt"
            try "ok".write(toFile: control, atomically: true, encoding: .utf8)

            let approvalStore = try ApprovalStore(baseDirectory: dir.appendingPathComponent("approvals"))
            let jail = try PathJail(allowRoots: [notes])
            let sup = ProcessSupervisor(jail: jail, approvalStore: approvalStore, sandboxMode: .auto)
            let sbpl = sup.buildSeatbeltProfile(home: realHome)
            func canRead(_ path: String) throws -> Bool {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
                p.arguments = ["-p", sbpl, "/bin/cat", path]
                p.standardOutput = FileHandle.nullDevice
                p.standardError = FileHandle.nullDevice
                try p.run()
                p.waitUntilExit()
                return p.terminationStatus == 0
            }
            try check(try canRead(control), "Seatbelt must still allow ordinary files")
            for file in dummyFiles {
                try check(!(try canRead(file)), "Seatbelt must block reading \(file.dropFirst(realHome.count))")
            }
            try checkEqual(ProcessSupervisor.deniedHomeSecretPaths.count, 28)
            // Fixed list, so a path dropped from the source list fails here too.
            for must in [".ssh", ".aws", ".gnupg", ".kube", ".laconiq/corridor", ".config/gh", ".netrc", ".git-credentials", ".docker", ".codex",
                         ".claude", ".claude.json", ".gemini", ".npmrc", ".pypirc", ".config/gcloud", ".azure",
                         ".zsh_history", ".bash_history", ".local/share/fish", "Library/Keychains", "Library/Cookies",
                         "Library/Application Support/Google/Chrome", "Library/Application Support/Firefox",
                         "Library/Safari", "Library/Containers/com.apple.Safari", "Library/Messages", "Library/Mail"] {
                try check(ProcessSupervisor.deniedHomeSecretPaths.contains(must), "\(must) must stay blocked")
            }

            // Writes: even when the whole fake home is an allowed root, the deny block wins.
            let writeJail = try PathJail(allowRoots: [realHome])
            let writeSup = ProcessSupervisor(jail: writeJail, approvalStore: approvalStore, sandboxMode: .auto)
            let writeProfile = writeSup.buildSeatbeltProfile(home: realHome)
            func canWrite(_ path: String) throws -> Bool {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
                p.arguments = ["-p", writeProfile, "/usr/bin/touch", path]
                p.standardOutput = FileHandle.nullDevice
                p.standardError = FileHandle.nullDevice
                try p.run()
                p.waitUntilExit()
                return p.terminationStatus == 0
            }
            try check(try canWrite(notes + "/new.txt"), "Seatbelt must still allow writes in the allowed folder")
            for file in dummyFiles {
                try check(!(try canWrite(file)), "Seatbelt must block writing \(file.dropFirst(realHome.count))")
            }

            // Symlinks: a secret folder that points somewhere else is blocked at its real target too.
            let linkHome = ProcessSupervisor.realPath(dir.appendingPathComponent("linkhome", isDirectory: true).path)
            let elsewhere = ProcessSupervisor.realPath(dir.path) + "/elsewhere-ssh"
            try fm.createDirectory(atPath: linkHome, withIntermediateDirectories: true)
            try fm.createDirectory(atPath: elsewhere, withIntermediateDirectories: true)
            try "dummy".write(toFile: elsewhere + "/id_test", atomically: true, encoding: .utf8)
            try fm.createSymbolicLink(atPath: linkHome + "/.ssh", withDestinationPath: elsewhere)
            // A dangling link: .aws points at a folder that only appears after the profile is built.
            let later = ProcessSupervisor.realPath(dir.path) + "/later-aws"
            try fm.createSymbolicLink(atPath: linkHome + "/.aws", withDestinationPath: later)
            // The whole temp folder is an allowed root, so only the deny block can stop these writes.
            let linkJail = try PathJail(allowRoots: [ProcessSupervisor.realPath(dir.path)])
            let linkSup = ProcessSupervisor(jail: linkJail, approvalStore: approvalStore, sandboxMode: .auto)
            let linkProfile = linkSup.buildSeatbeltProfile(home: linkHome)
            try check(linkProfile.contains("(subpath \"\(elsewhere)\")"), "the symlink target must be denied")
            try check(linkProfile.contains("(subpath \"\(later)\")"), "a dangling symlink target must be denied")
            // A symlinked parent folder whose last folder does not exist yet (Library -> elsewhere, no Mail).
            let libHome = ProcessSupervisor.realPath(dir.appendingPathComponent("libhome", isDirectory: true).path)
            let libElsewhere = ProcessSupervisor.realPath(dir.path) + "/elsewhere-library"
            try fm.createDirectory(atPath: libHome, withIntermediateDirectories: true)
            try fm.createDirectory(atPath: libElsewhere, withIntermediateDirectories: true)
            try fm.createSymbolicLink(atPath: libHome + "/Library", withDestinationPath: libElsewhere)
            let libProfile = linkSup.buildSeatbeltProfile(home: libHome)
            try check(libProfile.contains("(subpath \"\(libElsewhere)/Mail\")"), "Mail under a symlinked Library must be denied before it exists")
            // A chain of 12 links (more than the old limit of 8) ending at a missing target.
            let chainHome = ProcessSupervisor.realPath(dir.appendingPathComponent("chainhome", isDirectory: true).path)
            let chainBase = ProcessSupervisor.realPath(dir.path)
            try fm.createDirectory(atPath: chainHome, withIntermediateDirectories: true)
            try fm.createSymbolicLink(atPath: chainHome + "/.gnupg", withDestinationPath: chainBase + "/hop1")
            for i in 1..<12 {
                try fm.createSymbolicLink(atPath: chainBase + "/hop\(i)", withDestinationPath: chainBase + "/hop\(i + 1)")
            }
            try fm.createSymbolicLink(atPath: chainBase + "/hop12", withDestinationPath: chainBase + "/final-gnupg")
            let chainProfile = linkSup.buildSeatbeltProfile(home: chainHome)
            try check(chainProfile.contains("(subpath \"\(chainBase)/final-gnupg\")"), "the end of a long symlink chain must be denied")
            // A dangling Library link: Mail under its missing target must be denied.
            let dlHome = ProcessSupervisor.realPath(dir.appendingPathComponent("dlhome", isDirectory: true).path)
            try fm.createDirectory(atPath: dlHome, withIntermediateDirectories: true)
            try fm.createSymbolicLink(atPath: dlHome + "/Library", withDestinationPath: chainBase + "/missing-library")
            let dlProfile = linkSup.buildSeatbeltProfile(home: dlHome)
            try check(dlProfile.contains("(subpath \"\(chainBase)/missing-library/Mail\")"), "Mail under a dangling Library link must be denied")
            // A dangling relative link with "..": the denied path is normalized.
            let dotHome = ProcessSupervisor.realPath(dir.appendingPathComponent("dothome", isDirectory: true).path)
            try fm.createDirectory(atPath: dotHome, withIntermediateDirectories: true)
            try fm.createSymbolicLink(atPath: dotHome + "/.azure", withDestinationPath: "../dot-missing")
            let dotProfile = linkSup.buildSeatbeltProfile(home: dotHome)
            try check(dotProfile.contains("(subpath \"\(chainBase)/dot-missing\")"), "a .. link target must be denied in normalized form")
            try fm.createDirectory(atPath: later, withIntermediateDirectories: true)
            try "dummy".write(toFile: later + "/credentials", atomically: true, encoding: .utf8)
            func runs(_ tool: String, _ path: String) throws -> Bool {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
                p.arguments = ["-p", linkProfile, tool, path]
                p.standardOutput = FileHandle.nullDevice
                p.standardError = FileHandle.nullDevice
                try p.run()
                p.waitUntilExit()
                return p.terminationStatus == 0
            }
            try check(try runs("/usr/bin/touch", ProcessSupervisor.realPath(dir.path) + "/open.txt"), "the allowed root must stay writable")
            for path in [linkHome + "/.ssh/id_test", elsewhere + "/id_test", linkHome + "/.aws/credentials", later + "/credentials"] {
                try check(!(try runs("/bin/cat", path)), "Seatbelt must block reading \(path) through a symlinked secret folder")
                try check(!(try runs("/usr/bin/touch", path)), "Seatbelt must block writing \(path) through a symlinked secret folder")
            }
        }
        #endif
    }

    runner.run("ps outside the sandbox (sandbox off or unavailable) keeps the same checks and -c") {
        #if os(macOS)
        try checkEqual(try ProcessSupervisor.unwrappedLaunch(executablePath: "/bin/ps", arguments: ["-ax"]).arguments, ["-c", "-ax"])
        for bad in [["-E"], ["-o", "args"], ["-axE"], ["-e"]] {
            var refused = false
            do { _ = try ProcessSupervisor.unwrappedLaunch(executablePath: "/bin/ps", arguments: bad) } catch { refused = true }
            try check(refused, "ps \(bad) must be refused outside the sandbox")
        }
        try checkEqual(try ProcessSupervisor.unwrappedLaunch(executablePath: "/bin/echo", arguments: ["-E"]).arguments, ["-E"])
        try withTempDir { dir in
            let approvalStore = try ApprovalStore(baseDirectory: dir.appendingPathComponent("approvals"))
            let jail = try PathJail(allowRoots: [dir.path])
            let sup = ProcessSupervisor(jail: jail, approvalStore: approvalStore, sandboxMode: .auto, autoApproveScopedProc: true)
            for bad in [["-e"], ["-E"], ["-o", "pid,args"]] {
                var refused = false
                do {
                    if case .executed = try sup.startProcess(executable: "/bin/ps", arguments: bad, cwd: dir.path) {
                        refused = false
                    } else {
                        refused = true
                    }
                } catch { refused = true }
                try check(refused, "ps \(bad) must be refused in auto mode")
            }
        }
        #endif
    }

    runner.run("Agent cache environment points every build cache into the private cache folder") {
        let env = ProcessSupervisor.agentCacheEnvironment(cacheRoot: "/c")
        for key in ["XDG_CACHE_HOME", "npm_config_cache", "PIP_CACHE_DIR", "CARGO_HOME", "GOMODCACHE", "GRADLE_USER_HOME", "CLANG_MODULE_CACHE_PATH"] {
            try check(env[key]?.hasPrefix("/c/") == true, "\(key) must live under the agent cache")
        }
    }

    runner.run("Seatbelt profile opens only the agent cache and build temp folders, keeps secrets denied last") {
        try withTempDir { dir in
            let ws = dir.appendingPathComponent("ws", isDirectory: true)
            try FileManager.default.createDirectory(at: ws, withIntermediateDirectories: true)
            let approvalStore = try ApprovalStore(baseDirectory: dir.appendingPathComponent("approvals"))
            let jail = try PathJail(allowRoots: [ws.path])
            let cache = dir.appendingPathComponent("agent-cache", isDirectory: true).path
            let sup = ProcessSupervisor(jail: jail, approvalStore: approvalStore, sandboxMode: .auto, agentCacheDirectory: cache)
            let sbpl = sup.buildSeatbeltProfile()
            let home = ProcessSupervisor.realPath(FileManager.default.homeDirectoryForCurrentUser.path)

            try check(sbpl.contains("(subpath \"\(sup.agentCacheDirectory)\")"), "agent cache must be writable")
            for shared in ["Library/Caches", ".cache", ".npm", ".cargo", ".cargo/registry", "go/pkg/mod", ".m2/repository", ".gradle/caches", "Library/Developer", ".config"] {
                try check(!sbpl.contains("(subpath \"\(home)/\(shared)\")"), "\(shared) is shared with the user's own tools and must stay closed")
            }
            try check(!sbpl.contains("(subpath \"\(home)\")"), "HOME itself must not become writable")
            try check(!sbpl.contains("  (subpath \"/tmp\")"))
            try check(!sbpl.contains("  (subpath \"/private/tmp\")"))
            #if os(macOS)
            try check(sup.isolatedScratchDirectory.hasPrefix("/private/"), "Scratch dir must keep /private so the sandbox matches it")
            try check(sup.agentCacheDirectory.hasPrefix("/private/"), "Agent cache must be a real path")
            if let userTemp = ProcessSupervisor.darwinUserTempDirectory() {
                try check(userTemp.hasPrefix("/private/var/folders/"), "user temp must be a real path, got \(userTemp)")
                try check(sbpl.contains("(subpath \"\(userTemp)/TemporaryItems\")"))
                try check(sbpl.contains("/TemporaryDirectory[.][^/]+(/|$)"))
                try check(!sbpl.contains("(subpath \"\(userTemp)\")"), "the whole per-user temp folder must stay closed")
            }
            #endif
            guard let allow = sbpl.range(of: sup.agentCacheDirectory),
                  let denyRange = sbpl.range(of: "(deny file-read* file-write*", options: .backwards) else {
                throw TestFailure("profile missing allow or deny block")
            }
            try check(denyRange.lowerBound > allow.lowerBound, "Secret deny rules must come after the allow rules")
            try check(sbpl[denyRange.lowerBound...].contains(".ssh"))
            try check(sbpl[denyRange.lowerBound...].contains("Library/Keychains"))
        }
    }

    runner.run("proc_status wait returns when output arrives instead of after the full wait") {
        try withTempDir { dir in
            let ws = dir.appendingPathComponent("ws", isDirectory: true)
            try FileManager.default.createDirectory(at: ws, withIntermediateDirectories: true)
            let approvalStore = try ApprovalStore(baseDirectory: dir.appendingPathComponent("approvals"))
            let jail = try PathJail(allowRoots: [ws.path])
            let sup = ProcessSupervisor(jail: jail, approvalStore: approvalStore, autoApproveScopedProc: true,
                                        agentCacheDirectory: dir.appendingPathComponent("agent-cache").path)
            guard case .executed(let p) = try sup.startProcess(
                executable: "/bin/sh", arguments: ["-c", "sleep 0.3; echo corridor-wait-done"], cwd: ws.path
            ) else { throw TestFailure("Expected execution") }
            let started = Date()
            var snap = try sup.getStatus(procSessionId: p.procSessionId, cursorOffset: p.nextOffset, waitMilliseconds: 8_000)
            let elapsed = Date().timeIntervalSince(started)
            var text = p.outputText + snap.outputText
            if !text.contains("corridor-wait-done") {
                snap = try sup.getStatus(procSessionId: p.procSessionId, cursorOffset: snap.nextOffset, waitMilliseconds: 2_000)
                text += snap.outputText
            }
            try check(text.contains("corridor-wait-done"), "wait_ms must return the new output")
            try check(elapsed < 5.0, "wait_ms must stop early, took \(elapsed)s")

            let quick = Date()
            _ = try sup.getStatus(procSessionId: p.procSessionId, cursorOffset: snap.nextOffset, waitMilliseconds: -50)
            try check(Date().timeIntervalSince(quick) < 1.0, "A negative wait returns at once")
        }
    }

    runner.run("Open and Save panels always ask") {
        try check(SessionApprovalPolicy.alwaysAskBundleIds.contains("com.apple.appkit.xpc.openAndSavePanelService"))
    }

    #if os(macOS)
    runner.run("Strict sandbox: ps runs, agent cache is writable, shared caches, ~/.config and HOME stay closed") {
        guard !ProcessSupervisor.isHostProcessAlreadySandboxed(),
              FileManager.default.isExecutableFile(atPath: "/usr/bin/sandbox-exec") else { return }
        try withTempDir { dir in
            let ws = dir.appendingPathComponent("ws", isDirectory: true)
            try FileManager.default.createDirectory(at: ws, withIntermediateDirectories: true)
            let approvalStore = try ApprovalStore(baseDirectory: dir.appendingPathComponent("approvals"))
            let jail = try PathJail(allowRoots: [ws.path])
            let sup = ProcessSupervisor(jail: jail, approvalStore: approvalStore, sandboxMode: .strict, autoApproveScopedProc: true,
                                        agentCacheDirectory: dir.appendingPathComponent("agent-cache").path)

            func runToEnd(_ exe: String, _ args: [String]) throws -> String {
                guard case .executed(let p) = try sup.startProcess(executable: exe, arguments: args, cwd: ws.path) else {
                    throw TestFailure("Expected execution of \(exe)")
                }
                var snap = p
                var text = p.outputText
                let deadline = Date().addingTimeInterval(8.0)
                while snap.isRunning && Date() < deadline {
                    snap = try sup.getStatus(procSessionId: p.procSessionId, cursorOffset: snap.nextOffset, waitMilliseconds: 500)
                    text += snap.outputText
                }
                text += try sup.getStatus(procSessionId: p.procSessionId, cursorOffset: snap.nextOffset).outputText
                return text
            }

            let me = String(getpid())
            let psOut = try runToEnd("/bin/ps", ["-p", me, "-o", "pid="])
            try check(psOut.contains(me), "ps must list this process, got: \(psOut)")
            for bad in [["-E", "-p", me], ["-e", "-p", me], ["-p", me, "-o", "pid,args"]] {
                var refused = false
                do {
                    let out = try runToEnd("/bin/ps", bad)
                    try check(!out.contains("PATH="), "ps \(bad) must not show environments")
                } catch let error as CommanderError where error.code == .procCommandDenylist {
                    refused = true
                }
                try check(refused, "ps \(bad) must be refused in strict mode")
            }

            let home = ProcessSupervisor.realPath(FileManager.default.homeDirectoryForCurrentUser.path)
            let tag = UUID().uuidString.lowercased()
            let sharedCacheFile = "\(home)/Library/Caches/corridor-sb-neg-\(tag).txt"
            let configFile = "\(home)/.config/corridor-sb-neg-\(tag).txt"
            let homeFile = "\(home)/.corridor-sb-neg-\(tag).txt"
            defer {
                for f in [sharedCacheFile, configFile, homeFile] { try? FileManager.default.removeItem(atPath: f) }
            }
            let probe = [
                "(mkdir -p \"$XDG_CACHE_HOME\" && echo ok > \"$XDG_CACHE_HOME/pos-\(tag).txt\" && printf 'AGENT_CACHE_OK ')",
                "(echo bad > \"\(sharedCacheFile)\" 2>/dev/null || printf 'BLK_SHARED_CACHE ')",
                "(echo bad > \"\(configFile)\" 2>/dev/null || printf 'BLK_CONFIG ')",
                "(echo bad > \"\(homeFile)\" 2>/dev/null || printf 'BLK_HOME ')",
                "(echo ok > \"$TMPDIR/scratch.txt\" && printf 'SCRATCH_OK ')"
            ].joined(separator: "; ")
            let out = try runToEnd("/bin/sh", ["-c", probe])
            try check(out.contains("AGENT_CACHE_OK"), "agent cache must be writable: \(out)")
            try check(out.contains("SCRATCH_OK"), "scratch TMPDIR must be writable: \(out)")
            try check(out.contains("BLK_SHARED_CACHE") && !FileManager.default.fileExists(atPath: sharedCacheFile), "~/Library/Caches must stay closed")
            try check(out.contains("BLK_CONFIG") && !FileManager.default.fileExists(atPath: configFile), "~/.config must stay closed")
            try check(out.contains("BLK_HOME") && !FileManager.default.fileExists(atPath: homeFile), "HOME must stay closed")
        }
    }
    #endif
}
