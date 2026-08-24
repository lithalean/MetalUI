// swift-tools-version: 6.2
import PackageDescription

// Mirror the app target's Swift settings so MetalUI keeps the same compiled
// semantics as MercuryEngine and the feature packages (same block as
// MenuFeature/Package.swift):
//   SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor
//   SWIFT_APPROACHABLE_CONCURRENCY = YES
//   SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY = YES
let sharedSwiftSettings: [SwiftSetting] = [
    .defaultIsolation(MainActor.self),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("InferSendableFromCaptures"),
    .enableUpcomingFeature("GlobalActorIsolatedTypesUsability"),
    .enableUpcomingFeature("DisableOutwardActorIsolation"),
    .enableUpcomingFeature("MemberImportVisibility")
]

let package = Package(
    name: "MetalUI",
    platforms: [
        .macOS(.v14),
        .iOS(.v17),
        .tvOS(.v17)
    ],
    products: [
        .library(name: "MetalUI", targets: ["MetalUI"])
    ],
    dependencies: [],   // zero package dependencies — Apple system frameworks only
    targets: [
        .target(
            name: "MetalUI",
            resources: [
                // .metal sources in Shaders/ are compiled into default.metallib
                // by Xcode's build system and land in Bundle.module automatically
                // (loaded via MUIShaderLibrary.make(device)) — same undeclared
                // convention as the feature packages. Resources/ is processed so
                // Bundle.module is generated.
                .process("Resources")
            ],
            swiftSettings: sharedSwiftSettings
        ),
        .testTarget(
            name: "MetalUITests",
            dependencies: ["MetalUI"],
            swiftSettings: sharedSwiftSettings
        )
    ],
    swiftLanguageModes: [.v5]
)
