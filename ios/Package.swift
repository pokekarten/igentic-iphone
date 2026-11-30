// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "iGenticIPhone",
    platforms: [
        .iOS("27.0"),
        .macOS(.v14)
    ],
    products: [
        .executable(name: "iGenticAgentCLI", targets: ["iGenticAgentCLI"]),
        .executable(name: "iGenticModelMigrationCheck", targets: ["iGenticModelMigrationCheck"]),
        .executable(name: "iGenticPluginPolicy", targets: ["iGenticPluginPolicy"]),
        .library(name: "AgentCore", targets: ["AgentCore"]),
        .library(name: "iGenticApp", targets: ["iGenticApp"]),
        .executable(name: "AppleFoundationBaselineHost", targets: ["AppleFoundationBaselineHost"]),
        .executable(name: "AppleOnDeviceProposalProbe", targets: ["AppleOnDeviceProposalProbe"])
    ],
    targets: [
        .executableTarget(name: "iGenticAgentCLI", dependencies: ["iGenticApp"]),
        .executableTarget(name: "iGenticModelMigrationCheck", dependencies: ["AgentCore"]),
        .executableTarget(name: "iGenticPluginPolicy", dependencies: ["AgentCore"]),
        .target(name: "AgentCore"),
        .executableTarget(name: "AppleOnDeviceProposalProbe", dependencies: ["AgentCore"]),
        .target(
            name: "iGenticApp",
            dependencies: ["AgentCore"],
            resources: [.process("Resources")]
        ),
        .target(name: "ModelResearchSupport"),
        .executableTarget(
            name: "AppleFoundationBaselineHost",
            dependencies: ["ModelResearchSupport"]
        ),
        .testTarget(name: "AgentCoreTests", dependencies: ["AgentCore"]),
        .testTarget(name: "iGenticAppTests", dependencies: ["iGenticApp", "AgentCore"]),
        .testTarget(name: "ModelResearchSupportTests", dependencies: ["ModelResearchSupport"])
    ]
)
