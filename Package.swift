// swift-tools-version: 6.2

import Foundation
import PackageDescription

/// PoolKit builds from its sources when they stand beside this package (`../ios`), else from its releases, this
/// version up to the next minor one.
let fromSource = FileManager.default.fileExists(atPath: Context.packageDirectory + "/../ios/Engine/SearchEngineKit/Sources")
let poolKitVersion: Version = "0.5.0"

let poolKit: Package.Dependency = fromSource
    ? .package(path: "../ios")
    : .package(url: "https://github.com/ram-company/pool-kit", .upToNextMinor(from: poolKitVersion))

func kit(_ product: String) -> Target.Dependency {
    .product(name: product, package: fromSource ? "ios" : "pool-kit")
}

/// The settings PoolKit's and the pool tool's targets use.
let strict: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("ImmutableWeakCaptures"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .treatWarning("ExplicitSendable", as: .error),
]

let package = Package(
    name: "PoolKitSPI",
    platforms: [
        .macOS(.v15),
    ],
    products: [
        // One product per macOS framework reached; none depends on another.
        .library(name: "PoolPhotosSPI", targets: ["PoolPhotosSPI"]),
        .library(name: "PoolVisionSPI", targets: ["PoolVisionSPI"]),
        .library(name: "PoolProcessSPI", targets: ["PoolProcessSPI"]),
    ],
    dependencies: [
        poolKit,
        // `#Obfuscate` for private API names, at the revision the Pool app pins (no tagged releases).
        .package(url: "https://github.com/Aeastr/SwiftMacros", revision: "a603ec87d17cf6dd7d9d0c1a4289784ca6cae63e"),
    ],
    targets: [
        .target(
            name: "PoolPhotosSPI",
            dependencies: [
                kit("PoolSources"),
                kit("PoolPhotoLibraryInternals"),
                .product(name: "SwiftMacros", package: "SwiftMacros"),
            ],
            swiftSettings: strict
        ),
        .target(
            name: "PoolVisionSPI",
            dependencies: [
                kit("PoolFaces"),
                .product(name: "SwiftMacros", package: "SwiftMacros"),
            ],
            swiftSettings: strict
        ),
        // For command-line hosts only.
        .target(
            name: "PoolProcessSPI",
            dependencies: [
                .product(name: "SwiftMacros", package: "SwiftMacros"),
            ],
            swiftSettings: strict
        ),
        // A test target names exactly the modules it imports.
        .testTarget(
            name: "PoolPhotosSPITests",
            dependencies: [
                "PoolPhotosSPI",
                kit("PoolSources"),
                kit("PoolPhotoLibraryInternals"),
                .product(name: "SwiftMacros", package: "SwiftMacros"),
            ],
            swiftSettings: strict
        ),
        .testTarget(name: "PoolVisionSPITests", dependencies: ["PoolVisionSPI"], swiftSettings: strict),
        .testTarget(name: "PoolProcessSPITests", dependencies: ["PoolProcessSPI"], swiftSettings: strict),
    ]
)
