import Foundation
#if canImport(Darwin)
import Darwin
#endif

// D6 round 2: Configure runs only the CLI bundled in the app's own Resources, and stops (writes
// nothing) when that CLI is missing or the CLI install step fails. Drives the compiled app through its
// headless entry without --cli-path (the same appConfigure path the buttons use). Test-side code only,
// so it also compiles at f3a69c0, where the app fell back to ~/.local/bin and ignored install errors.

#if os(macOS)
private func runApp(_ exe: String, _ args: [String], home: URL) throws -> (Int32, String, String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    var env = ProcessInfo.processInfo.environment
    env["HOME"] = home.path
    p.environment = env
    let outP = Pipe(), errP = Pipe()
    p.standardInput = FileHandle.nullDevice; p.standardOutput = outP; p.standardError = errP
    try p.run()
    var errData = Data()
    let done = DispatchSemaphore(value: 0)
    DispatchQueue.global().async { errData = errP.fileHandleForReading.readDataToEndOfFile(); done.signal() }
    let out = outP.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit(); done.wait()
    return (p.terminationStatus, String(decoding: out, as: UTF8.self), String(decoding: errData, as: UTF8.self))
}

/// A sandbox HOME with Cursor detected (an existing `{}` config) and nothing else.
private func makeHome(_ dir: URL) throws -> (home: URL, cursor: URL) {
    let home = dir.appendingPathComponent("home", isDirectory: true)
    let cursor = home.appendingPathComponent(".cursor/mcp.json")
    try FileManager.default.createDirectory(at: cursor.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("{}\n".utf8).write(to: cursor)
    return (home, cursor)
}

private func compileApp(into exe: URL) throws {
    let repoRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    try FileManager.default.createDirectory(at: exe.deletingLastPathComponent(), withIntermediateDirectories: true)
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/swiftc")
    p.arguments = ["-framework", "AppKit", "-framework", "ApplicationServices",
                   repoRoot.appendingPathComponent("scripts/macos-app/LaconIQCorridorApp.swift").path, "-o", exe.path]
    let errP = Pipe(); p.standardOutput = Pipe(); p.standardError = errP
    try p.run()
    let err = errP.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    try checkEqual(p.terminationStatus, 0, "app failed to compile: \(String(decoding: err, as: UTF8.self))")
}
#endif

func registerAppConfigureRound2Tests(_ runner: TestRunner) {
    #if os(macOS)
    runner.run("D6 r2: Configure uses only the app's bundled CLI and stops when it is missing or the CLI install fails") {
        try withTempDir { dir in
            let cli = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("laconiq-corridor")
            try check(FileManager.default.isExecutableFile(atPath: cli.path), "laconiq-corridor binary not built at \(cli.path)")
            let fm = FileManager.default

            // Bare app (no bundled CLI) while a CLI sits in the user's ~/.local/bin: must not use it.
            let bareApp = dir.appendingPathComponent("bare/App")
            try compileApp(into: bareApp)
            let a = try makeHome(dir.appendingPathComponent("a"))
            let aBin = a.home.appendingPathComponent(".local/bin")
            try fm.createDirectory(at: aBin, withIntermediateDirectories: true)
            try fm.copyItem(at: cli, to: aBin.appendingPathComponent("laconiq-corridor"))
            let (c1, _, e1) = try runApp(bareApp.path, ["--test-configure-home", a.home.path, "--detected-only"], home: a.home)
            try check(c1 != 0, "missing bundled CLI must fail, got exit \(c1)")
            try check(e1.contains("bundled with this app is missing"), "missing bundled CLI error: \(e1)")
            try checkEqual(try String(contentsOf: a.cursor, encoding: .utf8), "{}\n", "no config may be written without the bundled CLI")
            try check(!fm.fileExists(atPath: a.home.appendingPathComponent(".laconiq").path), "no backup or setup run may happen")

            // App bundle with its CLI, but the CLI install step fails (~/.local is a file): must stop.
            let bundleApp = dir.appendingPathComponent("LaconIQ Corridor.app/Contents/MacOS/LaconIQCorridorApp")
            try compileApp(into: bundleApp)
            let resBin = dir.appendingPathComponent("LaconIQ Corridor.app/Contents/Resources/bin")
            try fm.createDirectory(at: resBin, withIntermediateDirectories: true)
            try fm.copyItem(at: cli, to: resBin.appendingPathComponent("laconiq-corridor"))
            _ = symlink("laconiq-corridor", resBin.appendingPathComponent("corridor").path)
            let b = try makeHome(dir.appendingPathComponent("b"))
            try Data("not a directory".utf8).write(to: b.home.appendingPathComponent(".local"))
            let (c2, _, e2) = try runApp(bundleApp.path, ["--test-configure-home", b.home.path, "--detected-only"], home: b.home)
            try check(c2 != 0, "a failed CLI install must stop Configure, got exit \(c2)")
            try check(e2.contains("Installing the command-line tool failed"), "install failure error: \(e2)")
            try checkEqual(try String(contentsOf: b.cursor, encoding: .utf8), "{}\n", "no config may be written after a failed install")

            // Control: same bundle, healthy home: installs the CLI, then configures through it.
            let c = try makeHome(dir.appendingPathComponent("c"))
            let (c3, o3, e3) = try runApp(bundleApp.path, ["--test-configure-home", c.home.path, "--detected-only"], home: c.home)
            try checkEqual(c3, 0, "control must configure: \(o3) \(e3)")
            let installed = c.home.appendingPathComponent(".local/bin/laconiq-corridor").path
            try check(fm.isExecutableFile(atPath: installed), "control: CLI installed into the test home")
            let text = try String(contentsOf: c.cursor, encoding: .utf8).replacingOccurrences(of: "\\/", with: "/")
            try check(text.contains("laconiq-corridor") && text.contains(installed), "control: Cursor configured with the installed CLI: \(text)")
        }
    }
    #endif
}
