#if os(macOS)
import Foundation
import AppKit
import ApplicationServices
import Darwin
import LaconiqCore

/// Protocol abstracting running application queries for hermetic testability
public protocol RunningAppRepresentable: Sendable {
    var processIdentifier: pid_t { get }
    var localizedName: String? { get }
    var bundleIdentifier: String? { get }
    var isActive: Bool { get }
    var isHidden: Bool { get }
    var launchDate: Date? { get }
}

extension NSRunningApplication: RunningAppRepresentable {}

/// macOS application resolution and process lifecycle inspection engine
public final class AppResolver: Sendable {
    public static let shared = AppResolver()

    public init() {}

    /// Extracts microsecond-precision process start time via proc_bsdinfo
    public func getProcessStartTime(pid: Int32) -> Double {
        var procInfo = proc_bsdinfo()
        let size = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &procInfo, Int32(MemoryLayout<proc_bsdinfo>.size))
        if size == MemoryLayout<proc_bsdinfo>.size {
            return Double(procInfo.pbi_start_tvsec) + Double(procInfo.pbi_start_tvusec) / 1_000_000.0
        }
        if let app = NSRunningApplication(processIdentifier: pid), let launchDate = app.launchDate {
            return launchDate.timeIntervalSince1970
        }
        return 0.0
    }

    /// Checks if a PID is currently alive and not terminated
    public func isProcessAlive(pid: Int32) -> Bool {
        if pid <= 0 { return false }
        if kill(pid, 0) != 0 && errno == ESRCH {
            return false
        }
        if let app = NSRunningApplication(processIdentifier: pid) {
            return !app.isTerminated
        }
        return true
    }

    /// Queries live macOS GUI applications without relying solely on a RunLoop-pumped
    /// `NSWorkspace.shared.runningApplications` snapshot. Fixes long-lived `corridor mcp`
    /// and background-thread `corridor serve` discovery of newly opened apps and immediate
    /// pruning of terminated apps.
    public func liveRunningApplications() -> [NSRunningApplication] {
        if Thread.isMainThread {
            for _ in 0..<4 {
                let res = CFRunLoopRunInMode(.defaultMode, 0.001, true)
                if res != .handledSource { break }
            }
        }

        var byPid: [pid_t: NSRunningApplication] = [:]
        var windowOwnerPids = Set<pid_t>()

        if let windowInfos = CGWindowListCopyWindowInfo([.excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for info in windowInfos {
                guard let pid = info[kCGWindowOwnerPID as String] as? Int32, pid > 0 else { continue }
                let layer = (info[kCGWindowLayer as String] as? Int) ?? 0
                if layer == 0 {
                    windowOwnerPids.insert(pid)
                }
                if byPid[pid] == nil, let fresh = NSRunningApplication(processIdentifier: pid) {
                    byPid[pid] = fresh
                }
            }
        }

        for cached in NSWorkspace.shared.runningApplications where cached.processIdentifier > 0 {
            let pid = cached.processIdentifier
            if let fresh = NSRunningApplication(processIdentifier: pid) {
                byPid[pid] = fresh
            } else {
                byPid[pid] = cached
            }
        }

        let estimatedCount = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        if estimatedCount > 0 {
            let capacity = Int(estimatedCount) / MemoryLayout<pid_t>.stride + 64
            var pids = [pid_t](repeating: 0, count: capacity)
            let actualBytes = pids.withUnsafeMutableBytes { rawBuf -> Int32 in
                guard let base = rawBuf.baseAddress else { return 0 }
                return proc_listpids(UInt32(PROC_ALL_PIDS), 0, base, Int32(rawBuf.count))
            }
            if actualBytes > 0 {
                let count = Int(actualBytes) / MemoryLayout<pid_t>.stride
                for i in 0..<min(count, pids.count) {
                    let pid = pids[i]
                    guard pid > 0, byPid[pid] == nil else { continue }
                    if let app = NSRunningApplication(processIdentifier: pid) {
                        byPid[pid] = app
                    }
                }
            }
        }

        return byPid.values.filter { app in
            let pid = app.processIdentifier
            guard pid > 0, !app.isTerminated, isProcessAlive(pid: pid) else { return false }
            let policy = app.activationPolicy
            return policy == .regular || policy == .accessory || windowOwnerPids.contains(pid)
        }
    }

    /// Lists running graphical applications sorted by name
    public func listApplications() -> [AppInfo] {
        let apps = liveRunningApplications()
        return apps.compactMap { app in
            guard let name = app.localizedName, !name.isEmpty, app.processIdentifier > 0 else { return nil }
            return AppInfo(
                pid: app.processIdentifier,
                name: name,
                bundleId: app.bundleIdentifier,
                isActive: app.isActive,
                isHidden: app.isHidden
            )
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Resolves an AppQuery against live macOS applications
    public func resolveApplication(query: AppQuery) throws -> ResolvedApp {
        let liveApps = liveRunningApplications()
        let matchedApp = try Self.resolve(query: query, from: liveApps)
        let startTime = getProcessStartTime(pid: matchedApp.processIdentifier)
        return ResolvedApp(
            pid: matchedApp.processIdentifier,
            name: matchedApp.localizedName ?? "Unknown",
            bundleId: matchedApp.bundleIdentifier,
            processStartTime: startTime > 0 ? startTime : (matchedApp.launchDate?.timeIntervalSince1970 ?? 0.0),
            isActive: matchedApp.isActive,
            isHidden: matchedApp.isHidden
        )
    }

    public static func resolve<T: RunningAppRepresentable>(
        query: AppQuery,
        from applications: [T]
    ) throws -> T {
        if let pid = query.pid {
            guard let match = applications.first(where: { $0.processIdentifier == pid }) else {
                throw DriverError.applicationNotFound(query: query)
            }
            if let bundleId = query.bundleId, !bundleId.isEmpty {
                guard let appBundle = match.bundleIdentifier,
                      appBundle.caseInsensitiveCompare(bundleId) == .orderedSame else {
                    throw DriverError.applicationNotFound(query: query)
                }
            }
            if let name = query.name, !name.trimmingCharacters(in: .whitespaces).isEmpty {
                let trimmedName = name.trimmingCharacters(in: .whitespaces)
                guard let appName = match.localizedName,
                      appName.caseInsensitiveCompare(trimmedName) == .orderedSame else {
                    throw DriverError.applicationNotFound(query: query)
                }
            }
            return match
        }

        if let bundleId = query.bundleId, !bundleId.isEmpty {
            let matches = applications.filter {
                $0.bundleIdentifier?.caseInsensitiveCompare(bundleId) == .orderedSame
            }
            if matches.count > 1 {
                throw DriverError.ambiguousApplicationName(
                    query: query,
                    candidates: matches.map { toAppInfo(from: $0) }
                )
            }
            guard let match = matches.first else {
                throw DriverError.applicationNotFound(query: query)
            }
            if let name = query.name, !name.trimmingCharacters(in: .whitespaces).isEmpty {
                let trimmedName = name.trimmingCharacters(in: .whitespaces)
                guard let appName = match.localizedName,
                      appName.caseInsensitiveCompare(trimmedName) == .orderedSame else {
                    throw DriverError.applicationNotFound(query: query)
                }
            }
            return match
        }

        guard let name = query.name, !name.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw DriverError.applicationNotFound(query: query)
        }

        let trimmedName = name.trimmingCharacters(in: .whitespaces)

        let exactMatches = applications.filter {
            guard let appName = $0.localizedName, !appName.isEmpty else { return false }
            return appName.caseInsensitiveCompare(trimmedName) == .orderedSame
        }

        if exactMatches.count > 1 {
            throw DriverError.ambiguousApplicationName(
                query: query,
                candidates: exactMatches.map { toAppInfo(from: $0) }
            )
        }

        if let singleExact = exactMatches.first {
            return singleExact
        }

        let partialMatches = applications.filter {
            guard let appName = $0.localizedName, !appName.isEmpty else { return false }
            return appName.lowercased().contains(trimmedName.lowercased())
        }

        if partialMatches.count > 1 {
            throw DriverError.ambiguousApplicationName(
                query: query,
                candidates: partialMatches.map { toAppInfo(from: $0) }
            )
        }

        guard let singlePartial = partialMatches.first else {
            throw DriverError.applicationNotFound(query: query)
        }

        return singlePartial
    }

    public static func toAppInfo<T: RunningAppRepresentable>(from app: T) -> AppInfo {
        AppInfo(
            pid: app.processIdentifier,
            name: app.localizedName ?? "Unknown",
            bundleId: app.bundleIdentifier,
            isActive: app.isActive,
            isHidden: app.isHidden
        )
    }

    public func listWindows() -> [WindowInfo] {
        guard let windowListInfo = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        var results: [WindowInfo] = []
        for info in windowListInfo {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? Int32,
                  let ownerName = info[kCGWindowOwnerName as String] as? String,
                  let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let windowNumber = info[kCGWindowNumber as String] as? Int else {
                continue
            }
            let rect = CGRect(
                x: (boundsDict["X"] as? Double) ?? 0,
                y: (boundsDict["Y"] as? Double) ?? 0,
                width: (boundsDict["Width"] as? Double) ?? 0,
                height: (boundsDict["Height"] as? Double) ?? 0
            )
            if rect.width < 10 || rect.height < 10 { continue }

            var title = (info[kCGWindowName as String] as? String) ?? ""
            let appElement = AXUIElementCreateApplication(pid)
            var roleVal: CFTypeRef?
            let isAccessible = AXUIElementCopyAttributeValue(appElement, kAXRoleAttribute as CFString, &roleVal) == .success

            if title.isEmpty && isAccessible {
                var windowsRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
                   let axWindows = windowsRef as? [AXUIElement] {
                    for axWin in axWindows {
                        var axTitleRef: CFTypeRef?
                        if AXUIElementCopyAttributeValue(axWin, kAXTitleAttribute as CFString, &axTitleRef) == .success,
                           let axTitle = axTitleRef as? String, !axTitle.isEmpty {
                            title = axTitle
                            break
                        }
                    }
                }
            }

            if title.isEmpty {
                title = ownerName
            }

            results.append(WindowInfo(
                id: "w-\(windowNumber)",
                title: title,
                appName: ownerName,
                pid: pid,
                bounds: WindowBounds(rect: rect),
                isFocused: false,
                isAccessible: isAccessible
            ))
        }
        return results
    }
}
#endif
