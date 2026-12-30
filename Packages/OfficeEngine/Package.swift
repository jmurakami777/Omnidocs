// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "OfficeEngine",
    platforms: [.iOS(.v18)],
    products: [
        .library(name: "OOXMLCore", targets: ["OOXMLCore"]),
        .library(name: "WordCore", targets: ["WordCore"]),
        .library(name: "FormulaCore", targets: ["FormulaCore"]),
        .library(name: "SheetCore", targets: ["SheetCore"]),
        .library(name: "SlideCore", targets: ["SlideCore"]),
    ],
    dependencies: [
        // 0.9.21
        .package(
            url: "https://github.com/weichsel/ZIPFoundation.git", revision: "e7048f0569f0ba37df26f8357f560b9d25e9a284"
        ),
    ],
    targets: [
        .target(name: "OOXMLCore", dependencies: [.product(name: "ZIPFoundation", package: "ZIPFoundation")]),
        .target(name: "WordCore", dependencies: ["OOXMLCore"]),
        .target(name: "FormulaCore"),
        .target(name: "SheetCore", dependencies: ["FormulaCore", "OOXMLCore"]),
        .target(name: "SlideCore", dependencies: ["OOXMLCore"]),
        .testTarget(
            name: "OOXMLCoreTests",
            dependencies: ["OOXMLCore", .product(name: "ZIPFoundation", package: "ZIPFoundation")]
        ),
        .testTarget(name: "WordCoreTests", dependencies: ["WordCore"], resources: [.copy("Files")]),
        .testTarget(name: "FormulaCoreTests", dependencies: ["FormulaCore"], resources: [.copy("Files")]),
        .testTarget(
            name: "SheetCoreTests", dependencies: ["SheetCore", "FormulaCore", "OOXMLCore"], resources: [.copy("Files")]
        ),
        .testTarget(name: "SlideCoreTests", dependencies: ["SlideCore", "OOXMLCore"], resources: [.copy("Files")]),
    ],
    swiftLanguageModes: [.v6]
)
