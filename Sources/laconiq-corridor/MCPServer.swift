import Foundation
import LaconiqCore
import LaconiqMock
#if os(macOS)
import LaconiqMacOS
#elseif os(Windows)
import LaconiqWindows
#elseif os(Linux)
import LaconiqLinux
#endif

/// Thin wrapper in executable target forwarding to LaconiqCore.MCPServerEngine
public final class MCPServer {
    private let engine: MCPServerEngine

    public init(driver: PlatformAccessibilityDriver? = nil) {
        let activeDriver: PlatformAccessibilityDriver
        if let d = driver {
            activeDriver = d
        } else {
            #if os(macOS)
            activeDriver = MacOSAccessibilityDriver.shared
            #elseif os(Windows)
            activeDriver = WindowsAccessibilityDriver()
            #elseif os(Linux)
            activeDriver = LinuxAccessibilityDriver()
            #else
            activeDriver = UnverifiedAccessibilityDriver(platformName: "Unknown")
            #endif
        }

        do {
            let service = try DesktopService(
                driver: activeDriver,
                configuration: DesktopServiceConfiguration(
                    requireApprovalForMutations: true,
                    allowPhysicalKeyboard: true
                )
            )
            self.engine = MCPServerEngine(service: service)
        } catch {
            fatalError("Failed to initialize MCPServer: \(error)")
        }
    }

    public init(service: DesktopServiceProtocol) {
        self.engine = MCPServerEngine(service: service)
    }

    public func run() {
        engine.run()
    }
}
