import Foundation

/// Prevents local or remote automation requests from targeting `laconiq-corridor`
/// itself or its floating approval HUD process.
public enum SelfTargetGuard {
    /// Canonical bundle and package identifiers protected against self-targeting.
    public static let protectedBundleIds: Set<String> = [
        "com.laconiq.corridor",
        "laconiq-corridor"
    ]

    /// Additional lowercase process display names guarded when an unbundled daemon has no bundle ID.
    private static let protectedProcessNames: Set<String> = [
        CorridorIdentity.appId.lowercased(),
        CorridorIdentity.packageId.lowercased(),
        CorridorIdentity.displayName.lowercased()
    ]

    /// Returns `true` when `pid` matches `selfPid` or `bundleId` matches a protected identifier.
    public static func isSelfTarget(
        pid: Int32,
        bundleId: String?,
        selfPid: Int32 = ProcessInfo.processInfo.processIdentifier
    ) -> Bool {
        if pid == selfPid {
            return true
        }
        guard let rawBundleId = bundleId else {
            return false
        }
        let normalized = rawBundleId
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return protectedBundleIds.contains(normalized)
    }

    /// Returns `true` when an `ElementLocator` points at `laconiq-corridor` or `selfPid`.
    public static func isSelfTarget(
        locator: ElementLocator,
        selfPid: Int32 = ProcessInfo.processInfo.processIdentifier
    ) -> Bool {
        isSelfTarget(
            pid: locator.targetPid,
            bundleId: locator.bundleId,
            selfPid: selfPid
        )
    }

    /// Returns `true` when a `ResolvedApp` points at `laconiq-corridor` or `selfPid`.
    public static func isSelfTarget(
        app: ResolvedApp,
        selfPid: Int32 = ProcessInfo.processInfo.processIdentifier
    ) -> Bool {
        if isSelfTarget(pid: app.pid, bundleId: app.bundleId, selfPid: selfPid) {
            return true
        }
        if app.bundleId == nil {
            let normalizedName = app.name
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            return protectedProcessNames.contains(normalizedName)
        }
        return false
    }

    /// Throws `RemoteError.selfTargetForbidden()` if `pid` or `bundleId` resolves to `laconiq-corridor`.
    public static func assertNotSelfTarget(
        pid: Int32,
        bundleId: String?,
        selfPid: Int32 = ProcessInfo.processInfo.processIdentifier
    ) throws {
        if isSelfTarget(pid: pid, bundleId: bundleId, selfPid: selfPid) {
            throw RemoteError.selfTargetForbidden()
        }
    }

    /// Throws `RemoteError.selfTargetForbidden()` if `locator` targets `laconiq-corridor`.
    public static func assertNotSelfTarget(
        locator: ElementLocator,
        selfPid: Int32 = ProcessInfo.processInfo.processIdentifier
    ) throws {
        try assertNotSelfTarget(
            pid: locator.targetPid,
            bundleId: locator.bundleId,
            selfPid: selfPid
        )
    }

    /// Throws `RemoteError.selfTargetForbidden()` if `app` resolves to `laconiq-corridor`.
    public static func assertNotSelfTarget(
        app: ResolvedApp,
        selfPid: Int32 = ProcessInfo.processInfo.processIdentifier
    ) throws {
        if isSelfTarget(app: app, selfPid: selfPid) {
            throw RemoteError.selfTargetForbidden()
        }
    }
}
