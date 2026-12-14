// swift-tools-version: 5.9
import PackageDescription

/// LaconIQ Corridor: the free local MCP server for Mac.
let package = Package(
    name: "laconiq-corridor",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "laconiq-corridor", targets: ["laconiq-corridor"]),
        .library(name: "LaconiqCore", targets: ["LaconiqCore"]),
        .library(name: "LaconiqCommander", targets: ["LaconiqCommander"]),
        .library(name: "LaconiqMacOS", targets: ["LaconiqMacOS"]),
        .library(name: "LaconiqMacOSHUD", targets: ["LaconiqMacOSHUD"]),
        .library(name: "LaconiqMock", targets: ["LaconiqMock"]),
    ],
    dependencies: [],
    targets: [
        .target(name: "LaconiqCore", dependencies: [], path: "Sources/LaconiqCore"),
        .target(name: "LaconiqCommander", dependencies: ["LaconiqCore"], path: "Sources/LaconiqCommander"),
        .target(name: "LaconiqMacOS", dependencies: ["LaconiqCore"], path: "Sources/LaconiqMacOS"),
        .target(name: "LaconiqMacOSHUD", dependencies: ["LaconiqCore"], path: "Sources/LaconiqMacOSHUD"),
        .target(name: "LaconiqMock", dependencies: ["LaconiqCore"], path: "Sources/LaconiqMock"),
        .executableTarget(
            name: "laconiq-corridor",
            dependencies: [
                "LaconiqCore",
                "LaconiqCommander",
                "LaconiqMock",
                .target(name: "LaconiqMacOS", condition: .when(platforms: [.macOS])),
                .target(name: "LaconiqMacOSHUD", condition: .when(platforms: [.macOS])),
            ],
            path: "Sources/laconiq-corridor"
        ),
        .executableTarget(
            name: "laconiq-corridor-tests",
            dependencies: [
                "LaconiqCore",
                "LaconiqCommander",
                "LaconiqMock",
                .target(name: "LaconiqMacOS", condition: .when(platforms: [.macOS])),
                .target(name: "LaconiqMacOSHUD", condition: .when(platforms: [.macOS])),
            ],
            path: "Tests/CorridorTests"
        ),
    ]
)
