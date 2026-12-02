// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "MinimalX",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "MinimalXCore",
            targets: ["MinimalXCore"]
        ),
        .executable(
            name: "MinimalX",
            targets: ["MinimalXApp"]
        ),
    ],
    targets: [
        .target(
            name: "MinimalXCore",
            resources: [
                .process("Resources"),
            ]
        ),
        .executableTarget(
            name: "MinimalXApp",
            dependencies: ["MinimalXCore"]
        ),
        .testTarget(
            name: "MinimalXCoreTests",
            dependencies: ["MinimalXCore"]
        ),
    ]
)
