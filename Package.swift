// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Saidright",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Saidright", targets: ["Saidright"]),
        .library(name: "SaidrightCore", targets: ["SaidrightCore"]),
    ],
    targets: [
        // Platform-neutral logic: modes, session state, hotkey detection, prompts,
        // response validation, persistence and migration. No AppKit, no audio.
        .target(name: "SaidrightCore", path: "Sources/SaidrightCore"),
        // Native speech engine (transcribe.cpp), built by scripts/build-engine.sh; see Vendor/README.md.
        .binaryTarget(name: "CTranscribe", path: "Vendor/CTranscribe.xcframework"),
        .target(
            name: "TranscribeCpp", dependencies: ["CTranscribe"], path: "Vendor/TranscribeCpp", exclude: ["LICENSE"],
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [
                .linkedLibrary("c++"),
                .linkedFramework("Accelerate"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
            ]
        ),
        // Recognition inside the app, shared with the measuring tool below.
        .target(name: "SaidrightSpeech", dependencies: ["SaidrightCore", "TranscribeCpp"], path: "Sources/SaidrightSpeech", swiftSettings: [.swiftLanguageMode(.v5)]),
        // Not shipped: runs the app's own engine over a list of recordings (docs/TESTING.md).
        .executableTarget(name: "EngineEval", dependencies: ["SaidrightCore", "SaidrightSpeech"], path: "Sources/EngineEval", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(
            name: "Saidright",
            dependencies: ["SaidrightCore", "SaidrightSpeech"],
            path: "Sources/Saidright",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("Security"),
                .linkedFramework("ApplicationServices"),
            ]
        ),
        .testTarget(name: "SaidrightCoreTests", dependencies: ["SaidrightCore"], path: "Tests/SaidrightCoreTests"),
    ]
)
