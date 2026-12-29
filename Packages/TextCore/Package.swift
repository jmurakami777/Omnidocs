// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TextCore",
    platforms: [.iOS(.v18)],
    products: [.library(name: "TextCore", targets: ["TextCore"])],
    targets: [
        .target(name: "TextCore"),
        .testTarget(name: "TextCoreTests", dependencies: ["TextCore"]),
    ],
    swiftLanguageModes: [.v6]
)
