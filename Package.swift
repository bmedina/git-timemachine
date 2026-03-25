// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "git-timemachine",
    platforms: [.macOS("15.0")],
    dependencies: [],
    targets: [
        .target(
            name: "TimeMachineCore",
            path: "Sources/TimeMachineCore",
            swiftSettings: [.unsafeFlags(["-warnings-as-errors"])]
        ),
        .target(
            name: "TimeMachineUI",
            dependencies: ["TimeMachineCore"],
            path: "Sources/TimeMachineUI",
            swiftSettings: [.unsafeFlags(["-warnings-as-errors"])]
        ),
        .executableTarget(
            name: "GitTimeMachineApp",
            dependencies: [
                "TimeMachineCore",
                "TimeMachineUI",
            ],
            path: "Sources/GitTimeMachine",
            swiftSettings: [.unsafeFlags(["-warnings-as-errors"])]
        ),
        .executableTarget(
            name: "git-timemachine",
            path: "Sources/CLI",
            swiftSettings: [.unsafeFlags(["-warnings-as-errors"])]
        ),
        .testTarget(
            name: "TimeMachineCoreTests",
            dependencies: ["TimeMachineCore"],
            path: "Tests/TimeMachineCoreTests",
            exclude: ["Fixtures"],
            swiftSettings: [.unsafeFlags(["-warnings-as-errors"])]
        ),
    ]
)
