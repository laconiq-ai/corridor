import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public struct TestFailure: Error, CustomStringConvertible {
    public let message: String
    public let file: String
    public let line: Int

    public init(_ message: String, file: String = #fileID, line: Int = #line) {
        self.message = message
        self.file = file
        self.line = line
    }

    public var description: String { "\(file):\(line): \(message)" }
}

public final class TestRunner {
    public private(set) var passedCount: Int = 0
    public private(set) var failedCount: Int = 0
    public private(set) var failures: [(name: String, error: String)] = []

    public init() {}

    public func run(_ name: String, _ body: () throws -> Void) {
        do {
            try body()
            passedCount += 1
            print("  [PASS] \(name)")
        } catch let failure as TestFailure {
            failedCount += 1
            failures.append((name: name, error: failure.description))
            print("  [FAIL] \(name) — \(failure.description)")
        } catch {
            failedCount += 1
            let detail = "\(error)"
            failures.append((name: name, error: detail))
            print("  [FAIL] \(name) — Unexpected error: \(detail)")
        }
    }

    @discardableResult
    public func printSummary() -> Bool {
        let total = passedCount + failedCount
        print("\nLaconIQ Corridor Test Summary: \(passedCount)/\(total) passed, \(failedCount) failed.")
        if !failures.isEmpty {
            print("Failures:")
            for entry in failures {
                print("  - \(entry.name): \(entry.error)")
            }
        }
        return failedCount == 0
    }
}

public func check(
    _ condition: @autoclosure () throws -> Bool,
    _ message: String = "Assertion failed",
    file: String = #fileID,
    line: Int = #line
) throws {
    if !(try condition()) {
        throw TestFailure(message, file: file, line: line)
    }
}

public func checkEqual<T: Equatable>(
    _ actual: T,
    _ expected: T,
    _ message: String = "",
    file: String = #fileID,
    line: Int = #line
) throws {
    if actual != expected {
        let context = message.isEmpty ? "" : " (\(message))"
        throw TestFailure("Expected \(expected), got \(actual)\(context)", file: file, line: line)
    }
}

public func checkThrows<E: Error>(
    _ expression: () throws -> Any,
    as errorType: E.Type,
    _ validate: ((E) throws -> Void)? = nil,
    file: String = #fileID,
    line: Int = #line
) throws {
    do {
        _ = try expression()
    } catch let matched as E {
        try validate?(matched)
        return
    } catch {
        throw TestFailure(
            "Expected error of type \(errorType), got \(type(of: error)): \(error)",
            file: file,
            line: line
        )
    }
    throw TestFailure("Expected \(errorType) to be thrown, but expression succeeded", file: file, line: line)
}

public func withTempDir(_ body: (URL) throws -> Void) throws {
    let root = FileManager.default.temporaryDirectory
    let dir = root.appendingPathComponent("laconiq-corridor-unit-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(
        at: dir,
        withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700]
    )
    _ = chmod(dir.path, mode_t(0o700))
    defer {
        try? FileManager.default.removeItem(at: dir)
    }
    try body(dir)
}

#if os(macOS)
/// Runs the built `laconiq-corridor` binary with an isolated HOME/TMPDIR/config. Kills it after
/// `timeout` seconds (a hung run returns whatever it printed so far).
final class CorridorCLI {
    let bin: String
    let dir: URL

    init(dir: URL) throws {
        bin = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("laconiq-corridor").path
        self.dir = dir
        try check(FileManager.default.isExecutableFile(atPath: bin), "laconiq-corridor binary not built at \(bin)")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("home"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("tmp"), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    func run(_ args: [String], env extra: [String: String] = [:], stdin: Data? = nil, timeout: Double = 25) throws -> (Int32, String, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: bin)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["HOME"] = dir.appendingPathComponent("home").path
        env["TMPDIR"] = dir.appendingPathComponent("tmp").path
        env["CORRIDOR_CONFIG_DIR"] = dir.appendingPathComponent("cfg").path
        env["CORRIDOR_SKIP_SYSTEM_APP_DETECT"] = "1"
        extra.forEach { env[$0.key] = $0.value }
        p.environment = env
        let inP = Pipe(), outP = Pipe(), errP = Pipe()
        p.standardInput = inP; p.standardOutput = outP; p.standardError = errP
        try p.run()
        if let stdin { inP.fileHandleForWriting.write(stdin) }
        try inP.fileHandleForWriting.close()
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        let out = outP.fileHandleForReading.readDataToEndOfFile(), err = errP.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit(); killer.cancel()
        return (p.terminationStatus, String(decoding: out, as: UTF8.self), String(decoding: err, as: UTF8.self))
    }
}
#endif
