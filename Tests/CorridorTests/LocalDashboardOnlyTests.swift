import Foundation
#if canImport(Darwin)
import Darwin
#endif

// The Local Permissions Dashboard in share/corridor-web is local only: it holds the local starter
// (local_server.py) and what it needs, no server.py and no relay_*.py, and `corridor up` starts it
// from the installed layout on 127.0.0.1.

private func ldRepoRoot() -> URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
}

private func ldRun(_ exe: String, _ args: [String], env: [String: String]? = nil, timeout: Double = 60) throws -> (Int32, String, String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    if let env { p.environment = env }
    let outP = Pipe(), errP = Pipe()
    p.standardInput = FileHandle.nullDevice; p.standardOutput = outP; p.standardError = errP
    try p.run()
    var errData = Data()
    let done = DispatchSemaphore(value: 0)
    DispatchQueue.global().async { errData = errP.fileHandleForReading.readDataToEndOfFile(); done.signal() }
    let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
    let out = outP.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit(); done.wait(); killer.cancel()
    return (p.terminationStatus, String(decoding: out, as: UTF8.self), String(decoding: errData, as: UTF8.self))
}

private func ldFreePort() -> Int {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    defer { close(fd) }
    var addr = sockaddr_in()
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_addr.s_addr = inet_addr("127.0.0.1")
    addr.sin_port = 0
    var len = socklen_t(MemoryLayout<sockaddr_in>.size)
    _ = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, len) } }
    _ = withUnsafeMutablePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) } }
    return Int(UInt16(bigEndian: addr.sin_port))
}

/// Raw HTTP/1.0 request with an explicit Host header; returns status code and body.
private func ldHTTP(port: Int, path: String, host: String) -> (Int, String) {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    defer { close(fd) }
    var addr = sockaddr_in()
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_addr.s_addr = inet_addr("127.0.0.1")
    addr.sin_port = in_port_t(UInt16(port).bigEndian)
    let ok = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
    guard ok == 0 else { return (0, "") }
    let req = "GET \(path) HTTP/1.0\r\nHost: \(host)\r\n\r\n"
    _ = req.withCString { send(fd, $0, strlen($0), 0) }
    var data = Data()
    var buf = [UInt8](repeating: 0, count: 65536)
    while true {
        let n = recv(fd, &buf, buf.count, 0)
        if n <= 0 { break }
        data.append(buf, count: n)
    }
    let text = String(decoding: data, as: UTF8.self)
    let status = Int(text.split(separator: " ", maxSplits: 2).dropFirst().first ?? "") ?? 0
    let body = text.components(separatedBy: "\r\n\r\n").dropFirst().joined(separator: "\r\n\r\n")
    return (status, body)
}

/// The dashboard source: CORRIDOR_TEST_WEB_SOURCE, else this repository's share/corridor-web.
private func ldWebSource() -> URL? {
    let candidates = [ProcessInfo.processInfo.environment["CORRIDOR_TEST_WEB_SOURCE"].map { URL(fileURLWithPath: $0) },
                      ldRepoRoot().appendingPathComponent("share/corridor-web")].compactMap { $0 }
    return candidates.first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("local_server.py").path) }
}

func registerLocalDashboardOnlyTests(_ runner: TestRunner) {
    #if os(macOS)
    if let webSource = ldWebSource() {
        runner.run("LOCAL1: share/corridor-web holds only local dashboard files: no server.py, no relay_*.py, no relay or invite wording") {
            let fm = FileManager.default
            let files = (fm.enumerator(atPath: webSource.path)?.allObjects as? [String]) ?? []
            try check(!files.isEmpty, "dashboard source is empty")
            for rel in files {
                let name = (rel as NSString).lastPathComponent
                try check(name != "server.py" && !name.hasPrefix("relay_"), "cloud relay file in the dashboard: \(rel)")
                try check(name != "__pycache__", "compiled cache in the dashboard: \(rel)")
                let ext = (name as NSString).pathExtension
                guard ["py", "js", "html", "css"].contains(ext) else { continue }
                let text = (try? String(contentsOf: webSource.appendingPathComponent(rel), encoding: .utf8))?.lowercased() ?? ""
                for word in ["relay", "invite", "tunnel", "oauth", "ed25519"] {
                    try check(!text.contains(word), "\(rel) mentions \(word)")
                }
            }
        }

        runner.run("LOCAL2: corridor up in a temp HOME starts local_server.py from the installed layout: /dashboard 200, state 200 with loopback Host, 403 with a bad Host") {
            try withTempDir { dir in
                let cli = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("laconiq-corridor")
                let inst = dir.appendingPathComponent("inst")
                try FileManager.default.createDirectory(at: inst.appendingPathComponent("bin"), withIntermediateDirectories: true)
                try FileManager.default.createDirectory(at: inst.appendingPathComponent("share"), withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: cli, to: inst.appendingPathComponent("bin/laconiq-corridor"))
                let web = inst.appendingPathComponent("share/corridor-web")
                try FileManager.default.copyItem(at: webSource, to: web)

                let home = dir.appendingPathComponent("home")
                let cfg = dir.appendingPathComponent("cfg")
                try FileManager.default.createDirectory(at: home.appendingPathComponent("Projects/demo"), withIntermediateDirectories: true)
                var env = ProcessInfo.processInfo.environment
                env["HOME"] = home.path; env["TMPDIR"] = dir.path; env["CORRIDOR_WEB_ROOT"] = nil
                env["CORRIDOR_SKIP_SYSTEM_APP_DETECT"] = "1"; env["PYTHONDONTWRITEBYTECODE"] = "1"
                let port = ldFreePort()
                let bin = inst.appendingPathComponent("bin/laconiq-corridor").path
                let (code, out, err) = try ldRun(bin, ["up", "--workspace", "~/Projects/demo", "--config-dir", cfg.path, "--port", String(port)], env: env)
                defer { _ = try? ldRun(bin, ["down", "--config-dir", cfg.path], env: env) }
                try checkEqual(code, 0, "corridor up failed: \(out) \(err)")

                let pid = (try? String(contentsOf: cfg.appendingPathComponent("dashboard.pid"), encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let (_, psOut, _) = try ldRun("/bin/ps", ["-p", pid, "-o", "command="])
                try check(psOut.contains("local_server.py") && psOut.contains(web.path), "dashboard must run local_server.py from the installed layout: \(psOut)")

                let (dSt, dBody) = ldHTTP(port: port, path: "/dashboard", host: "127.0.0.1:\(port)")
                try checkEqual(dSt, 200, "/dashboard")
                try check(dBody.contains("run only on your Mac"), "/dashboard must say it runs only on your Mac")
                try check(!dBody.lowercased().contains("relay"), "/dashboard must not mention a relay")
                let (sSt, sBody) = ldHTTP(port: port, path: "/api/local/state", host: "127.0.0.1:\(port)")
                try checkEqual(sSt, 200, "/api/local/state with a loopback Host: \(sBody)")
                try check(sBody.contains("\"live\""), "state must be live: \(sBody)")
                try check(!sBody.contains("paired_operators"), "state must not carry remote operators: \(sBody)")
                let (bSt, bBody) = ldHTTP(port: port, path: "/api/local/state", host: "evil.example")
                try checkEqual(bSt, 403, "/api/local/state with a bad Host: \(bBody)")
            }
        }
    } else {
        print("  [NOT REGISTERED] LOCAL1/LOCAL2: share/corridor-web/local_server.py not found; set CORRIDOR_TEST_WEB_SOURCE")
    }
    #endif
}
