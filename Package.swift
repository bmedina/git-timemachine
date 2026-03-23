// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "git-timemachine",
    platforms: [.macOS("15.0")],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.3.0"),
    ],
    targets: [
        .target(
            name: "TimeMachineCore",
            path: "Sources/TimeMachineCore"
        ),
        .target(
            name: "TimeMachineUI",
            dependencies: ["TimeMachineCore"],
            path: "Sources/TimeMachineUI"
        ),
        .executableTarget(
            name: "git-timemachine",
            dependencies: [
                "TimeMachineCore",
                "TimeMachineUI",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            path: "Sources/GitTimeMachine"
        ),
        .testTarget(
            name: "TimeMachineCoreTests",
            dependencies: ["TimeMachineCore"],
            path: "Tests/TimeMachineCoreTests",
            exclude: ["Fixtures"]
        ),
    ]
)
