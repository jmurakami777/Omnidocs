// swift-tools-version: 6.2
import PackageDescription

// Not the app: that is defined in project.yml. This builds and tests the screen logic without the
// screens, so that a Linux machine can check it within a minute.
let package = Package(
    name: "OmniDocs",
    platforms: [.iOS(.v18)],
    dependencies: [.package(path: "Packages/ArchiveEngine"), .package(path: "Packages/CoreStorage")],
    targets: [
        .target(
            name: "OmniDocs",
            dependencies: [
                .product(name: "ArchiveCore", package: "ArchiveEngine"),
                .product(name: "StorageCore", package: "CoreStorage"),
            ],
            path: "App",
            exclude: ["Tests", "UITests", "Resources"],
            sources: ["Shared/Models", "Features/Archive/Models", "Features/FileHub/Models"]
        ),
        .testTarget(
            name: "OmniDocsTests",
            dependencies: [
                "OmniDocs",
                .product(name: "ArchiveEngine", package: "ArchiveEngine"),
                .product(name: "CoreStorage", package: "CoreStorage"),
                .product(name: "StorageTestSupport", package: "CoreStorage"),
            ],
            path: "App/Tests",
            sources: ["Models"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
