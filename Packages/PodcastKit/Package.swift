// swift-tools-version: 6.0
import PackageDescription

// SwiftData and AVFoundation exist only on Apple platforms; on Linux (CI) the package is PodcastCore alone.
#if os(Linux)
let appleOnlyProducts: [Product] = []
let appleOnlyTargets: [Target] = []
#else
let appleOnlyProducts: [Product] = [
    .library(name: "PodcastStore", targets: ["PodcastStore"]),
    .library(name: "PodcastPlayback", targets: ["PodcastPlayback"])
]
let appleOnlyTargets: [Target] = [
    // SwiftData persistence.
    .target(name: "PodcastStore", dependencies: ["PodcastCore"], resources: [.process("Resources")]),
    // AVFoundation playback, MediaPlayer remote commands, background downloads (not on tvOS: it streams only).
    .target(name: "PodcastPlayback", dependencies: ["PodcastCore", "PodcastStore"], resources: [.process("Resources")]),
    .testTarget(name: "PodcastStoreTests", dependencies: ["PodcastStore", "PodcastCore"])
]
#endif

let package = Package(
    name: "PodcastKit",
    // English (British spelling) is the base; the app and these modules also ship el, es, es-MX, es-419, it and fr.
    defaultLocalization: "en",
    platforms: [.iOS("26.0"), .macOS("26.0"), .tvOS("26.0"), .watchOS("26.0")],
    products: [
        .library(name: "PodcastCore", targets: ["PodcastCore"])
    ] + appleOnlyProducts,
    targets: [
        // Pure Foundation: parsing, models, networking. No Apple-only frameworks except
        // CryptoKit behind `canImport`, so the parser tests also run on Linux.
        .target(name: "PodcastCore"),
        .testTarget(
            name: "PodcastCoreTests",
            dependencies: ["PodcastCore"],
            resources: [.copy("Fixtures")]
        )
    ] + appleOnlyTargets,
    swiftLanguageModes: [.v5]
)
