import Foundation
import LaconiqCore
import LaconiqCommander
import LaconiqMock
#if os(macOS)
import LaconiqMacOS
import LaconiqMacOSHUD
#endif

// Determine driver: Mock or native macOS.
let args = CommandLine.arguments
let isMock = args.contains("--mock")
let driver: PlatformAccessibilityDriver

if isMock {
    driver = MockAccessibilityDriver()
} else {
    #if os(macOS)
    driver = MacOSAccessibilityDriver.shared
    #else
    driver = UnverifiedAccessibilityDriver(platformName: "Unknown")
    #endif
}

let resolvedSubcommand = LocalCommands.firstSubcommand(in: args)
let hasHelpFlag = args.contains("--help") || args.contains("-h")
let isMcp = (args.contains("--mcp") || resolvedSubcommand == "mcp") && !hasHelpFlag

if isMcp {
    var brokerContext: BrokerContext? = nil
    var toolFilter: MCPToolFilter? = nil
    var auditEmitter: AuditEmitterProtocol? = nil

    // Free local MCP is the default: no broker file and no account.
    // LACONIQ_MCP_BROKER_CONTEXT stays optional. A set but invalid file still fails closed.
    if let envPath = ProcessInfo.processInfo.environment[BrokerContext.contextEnvironmentVariable], !envPath.isEmpty {
        do {
            let ctx = try BrokerContext.loadFromEnvironment()
            brokerContext = ctx
            toolFilter = BrokerAllowlistGate(policy: ctx.effectivePolicy)
        } catch {
            let stderr = FileHandle.standardError
            stderr.write(Data("[LACONIQ_BROKER_FATAL] \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    do {
        auditEmitter = try AuditEmitter()
    } catch {
        let stderr = FileHandle.standardError
        stderr.write(Data("[LACONIQ_FATAL] Audit logging could not start: \(error.localizedDescription) Next: confirm this user can write the temporary directory, then start again.\n".utf8))
        exit(1)
    }

    do {
        let interaction = try CommanderBootstrap.parseInteractionConfig(arguments: args, isMock: isMock)
        let approvalStore = try ApprovalStore()
        #if os(macOS)
        let hudKeepAlive = LocalCommands.attachLiveApprovalHUDIfRequested(
            arguments: args,
            isMock: isMock,
            approvalStore: approvalStore,
            operatorLabel: "Local MCP Operator"
        )
        _ = hudKeepAlive
        #endif
        let (_, commanderPack) = try CommanderBootstrap.parseAndBuildPack(
            arguments: args,
            isMock: isMock,
            approvalStore: approvalStore
        )
        let service = try DesktopService(
            driver: driver,
            approvalStore: approvalStore,
            configuration: DesktopServiceConfiguration(
                requireApprovalForMutations: true,
                allowPhysicalKeyboard: interaction.allowKeyboard,
                interactionMode: interaction.mode,
                allowedApps: interaction.allowedApps
            )
        )
        let engine = MCPServerEngine(
            service: service,
            extensionPack: commanderPack,
            toolFilter: toolFilter,
            brokerContext: brokerContext,
            auditEmitter: auditEmitter
        )
        engine.run()
        exit(0)
    } catch let pErr as PermissionGrantError {
        let stderr = FileHandle.standardError
        stderr.write(Data("[LACONIQ_GRANT_FATAL] \(pErr.code.rawValue): \(pErr.reason)\n".utf8))
        exit(78)
    } catch let mErr as WorkspaceMemoryError {
        let stderr = FileHandle.standardError
        stderr.write(Data("[LACONIQ_MEMORY_FATAL] \(mErr.code.rawValue): \(mErr.reason)\n".utf8))
        exit(78)
    } catch let sErr as ServiceError {
        let stderr = FileHandle.standardError
        stderr.write(Data("[LACONIQ_FATAL] \(sErr.code): \(sErr.localizedDescription)\n".utf8))
        exit(sErr.exitCode)
    } catch let cmdErr as CommanderError {
        let stderr = FileHandle.standardError
        stderr.write(Data("[LACONIQ_COMMANDER_FATAL] \(cmdErr.code.rawValue): \(cmdErr.reason)\n".utf8))
        exit(cmdErr.cliExitCode)
    } catch {
        let stderr = FileHandle.standardError
        stderr.write(Data("[LACONIQ_FATAL] Desktop service could not start: \(error.localizedDescription) Next: read the reason, fix it, then start again.\n".utf8))
        exit(1)
    }
} else {
    if let localExit = LocalCommands.maybeExecute(arguments: args, driver: driver, isMock: isMock) {
        exit(localExit)
    }
    // Direct CLI execution is classified as Operator-Only
    let runner = CLIRunner(driver: driver)
    let exitCode = runner.execute(arguments: args)
    exit(exitCode)
}
