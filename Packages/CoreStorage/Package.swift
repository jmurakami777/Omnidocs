// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CoreStorage",
    platforms: [.iOS(.v18)],
    products: [
        .library(name: "StorageCore", targets: ["StorageCore"]),
        .library(name: "CoreStorage", targets: ["CoreStorage"]),
        // Only for tests, also those of the app.
        .library(name: "StorageTestSupport", targets: ["StorageTestSupport"]),
    ],
    dependencies: [
        .package(path: "../TextCore"),
        // The commit of 7.12.1. A tag can be moved, a commit cannot.
        .package(
            url: "https://github.com/groue/GRDB.swift.git",
            revision: "ba709ef3c4976c5bde0eea7e997d6a7e31ac1c8d"
        ),
    ],
    targets: [
        .target(name: "StorageCore", dependencies: ["TextCore"]),
        .target(
            name: "CoreStorage",
            dependencies: ["StorageCore", "TextCore", .product(name: "GRDB", package: "GRDB.swift")]
        ),
        .target(name: "StorageTestSupport", path: "Tests/StorageTestSupport"),
        .testTarget(name: "StorageCoreTests", dependencies: ["StorageCore", "StorageTestSupport"]),
        .testTarget(name: "CoreStorageTests", dependencies: [
            "CoreStorage", "StorageCore", "StorageTestSupport", "TextCore",
            .product(name: "GRDB", package: "GRDB.swift"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
