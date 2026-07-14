// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "VoiceEdit",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "VoiceEdit", targets: ["VoiceEditApp"]),
        .executable(name: "VoiceEditChecks", targets: ["VoiceEditChecks"]),
        .library(name: "VoiceEditCore", targets: ["VoiceEditCore"])
    ],
    targets: [
        .target(
            name: "VoiceEditCore",
            path: "Sources/VoiceEditCore"
        ),
        .executableTarget(
            name: "VoiceEditApp",
            dependencies: ["VoiceEditCore"],
            path: "Sources/VoiceEditApp"
        ),
        .executableTarget(
            name: "VoiceEditChecks",
            dependencies: ["VoiceEditCore"],
            path: "Sources/VoiceEditChecks"
        ),
        .testTarget(
            name: "VoiceEditCoreTests",
            dependencies: ["VoiceEditCore"],
            path: "Tests/VoiceEditCoreTests"
        )
    ]
)
