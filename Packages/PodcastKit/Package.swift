// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PodcastKit",
    platforms: [.iOS("26.0"), .macOS("26.0")],
    products: [
        .library(name: "PodcastCore", targets: ["PodcastCore"]),
        .library(name: "PodcastStore", targets: ["PodcastStore"]),
        .library(name: "PodcastPlayback", targets: ["PodcastPlayback"])
    ],
    targets: [
        // Pure Foundation: parsing, models, networking. No Apple-only frameworks except
        // CryptoKit behind `canImport`, so the parser tests also run on Linux.
        .target(name: "PodcastCore"),
        // SwiftData persistence.
        .target(name: "PodcastStore", dependencies: ["PodcastCore"]),
        // AVFoundation playback, MediaPlayer remote commands, background downloads.
        .target(name: "PodcastPlayback", dependencies: ["PodcastCore", "PodcastStore"]),
        .testTarget(
            name: "PodcastCoreTests",
            dependencies: ["PodcastCore"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "PodcastStoreTests", dependencies: ["PodcastStore", "PodcastCore"])
    ],
    swiftLanguageModes: [.v5]
)
