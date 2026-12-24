// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VikuTask",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "VikunjaCore", targets: ["VikunjaCore"]),
        .executable(name: "VikuTask", targets: ["VikuTask"])
    ],
    targets: [
        .target(
            name: "VikunjaCore",
            path: "Sources/VikunjaCore"
        ),
        .executableTarget(
            name: "VikuTask",
            dependencies: ["VikunjaCore"],
            path: "Sources/VikuTask",
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "VikunjaCoreTests",
            dependencies: ["VikunjaCore"],
            path: "Tests/VikunjaCoreTests"
        )
    ]
)
