import Foundation
import LaconiqCore
import LaconiqCommander
import LaconiqMock
#if os(macOS)
import LaconiqMacOS
#elseif os(Windows)
import LaconiqWindows
#elseif os(Linux)
import LaconiqLinux
#endif

enum CommanderBootstrap {
    static func parseInteractionConfig(
        arguments: [String],
        isMock: Bool
    ) throws -> (mode: DesktopInteractionMode, allowKeyboard: Bool, allowedApps: [String]) {
        let allowedApps = flagValues("--allow-app", in: arguments)
        let explicitLegacyKeyboard = arguments.contains("--enable-keyboard")
            || arguments.contains("--allow-physical-keyboard")
            || arguments.contains("-k")
            || ProcessInfo.processInfo.environment["LACONIQ_ALLOW_KEYBOARD"] == "1"

        let resolvedMode: DesktopInteractionMode
        if let rawMode = flagValue("--interaction-mode", in: arguments)
            ?? ProcessInfo.processInfo.environment["CORRIDOR_INTERACTION_MODE"] {
            guard let parsed = DesktopInteractionMode(rawValue: rawMode.lowercased()) else {
                throw ServiceError.invalidArgument(
                    argument: "--interaction-mode",
                    reason: "Unsupported interaction mode '\(rawMode)'. Expected 'background', 'handover', or 'isolated'."
                )
            }
            resolvedMode = parsed
        } else if explicitLegacyKeyboard {
            resolvedMode = .isolated
        } else {
            resolvedMode = .background
        }

        if resolvedMode == .isolated {
            let confirmed = arguments.contains("--confirm-isolated-session") || explicitLegacyKeyboard
            try IsolationAttestor.assertIsolatedSessionConfirmed(
                isMock: isMock,
                explicitConfirmationFlag: confirmed
            )
        }

        let allowKeyboard = (resolvedMode == .handover || resolvedMode == .isolated)
        return (resolvedMode, allowKeyboard, allowedApps)
    }

    static func parseAndBuildPack(
        arguments: [String],
        isMock: Bool,
        approvalStore: ApprovalStoreProtocol
    ) throws -> (profile: CapabilityProfile, pack: CommanderMCPToolPack?) {
        let useGrants = arguments.contains("--use-grants")
            || ProcessInfo.processInfo.environment["CORRIDOR_USE_GRANTS"] == "1"
        let enableMemory = arguments.contains("--enable-memory")
            || ProcessInfo.processInfo.environment["CORRIDOR_ENABLE_MEMORY"] == "1"

        let explicitProfileRaw = flagValue("--profile", in: arguments)
        let ledger: PermissionGrantLedger? = useGrants ? (try PermissionGrantLedger()) : nil
        let grantedRoots = (try? ledger?.activeWorkspaceRoots()) ?? []

        let profileRaw = explicitProfileRaw ?? ((!grantedRoots.isEmpty && useGrants) ? "commander" : "accessibility")
        guard let profile = CapabilityProfile(rawValue: profileRaw) else {
            throw ServiceError.invalidArgument(
                argument: "--profile",
                reason: "Unsupported profile '\(profileRaw)'. Expected 'accessibility' or 'commander'."
            )
        }

        guard profile == .commander else {
            return (.accessibility, nil)
        }

        if ProcessInfo.processInfo.environment["CORRIDOR_DISABLE_COMMANDER"] == "1" {
            throw CommanderError.profileToolDisabled("commander")
        }

        var roots = flagValues("--allow-root", in: arguments)
        for gRoot in grantedRoots where !roots.contains(gRoot) {
            if FileManager.default.fileExists(atPath: gRoot) {
                roots.append(gRoot)
            }
        }

        if roots.isEmpty && useGrants {
            // If launched via zero-config `corridor up` (`--use-grants`) and all folder grants expired/revoked,
            // gracefully fall back to 17 read-only/ticketed Accessibility tools instead of crashing MCP startup!
            return (.accessibility, nil)
        }
        guard !roots.isEmpty else {
            throw CommanderError.invalidAllowRoot()
        }

        let autoApproveAllScoped = arguments.contains("--auto-approve-scoped")
            || ProcessInfo.processInfo.environment["CORRIDOR_AUTO_APPROVE_SCOPED"] == "1"
        let autoApproveWrites = autoApproveAllScoped || arguments.contains("--auto-approve-scoped-writes")
        let autoApproveProc = autoApproveAllScoped || arguments.contains("--auto-approve-scoped-proc")

        var allowedTools: Set<String>? = nil
        if let rawTools = flagValue("--allow-tools", in: arguments) {
            let items = rawTools
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            allowedTools = Set(items)
        }

        let allowClipboard = !arguments.contains("--no-clipboard")
        let allowScreenshots = !arguments.contains("--no-screenshots")
        let allowProc = !arguments.contains("--no-proc")

        let sandboxMode: ProcessSandboxMode
        if arguments.contains("--no-sandbox-proc") {
            sandboxMode = .disabled
        } else if arguments.contains("--sandbox-proc") {
            sandboxMode = .strict
        } else {
            sandboxMode = .auto
        }

        let config = CommanderProfileConfig(
            allowRoots: roots,
            autoApproveScopedWrites: autoApproveWrites,
            autoApproveScopedProc: autoApproveProc,
            allowedTools: allowedTools,
            allowClipboard: allowClipboard,
            allowScreenshots: allowScreenshots,
            allowProcessExecution: allowProc,
            processSandboxMode: sandboxMode,
            enableWorkspaceMemory: enableMemory,
            usePermissionGrants: useGrants
        )
        let cmdDriver = makeCommanderDriver(isMock: isMock)
        let pack = try CommanderMCPToolPack(
            config: config,
            commanderDriver: cmdDriver,
            approvalStore: approvalStore,
            permissionLedger: ledger
        )
        return (.commander, pack)
    }

    static func makeCommanderDriver(isMock: Bool) -> CommanderDriverProtocol {
        if isMock { return MockCommanderDriver() }
        #if os(macOS)
        return MacOSCommanderDriver.shared
        #elseif os(Windows)
        return WindowsCommanderDriver()
        #elseif os(Linux)
        return LinuxCommanderDriver()
        #else
        return MockCommanderDriver()
        #endif
    }

    private static func flagValue(_ flag: String, in args: [String]) -> String? {
        guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
        return args[idx + 1]
    }

    private static func flagValues(_ flag: String, in args: [String]) -> [String] {
        var values: [String] = []
        var idx = 0
        while idx < args.count {
            if args[idx] == flag && idx + 1 < args.count {
                values.append(args[idx + 1])
                idx += 2
            } else {
                idx += 1
            }
        }
        return values
    }
}
