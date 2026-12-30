// swift-tools-version: 6.2
import PackageDescription

// Not the app: that is defined in project.yml. This builds and tests the screen logic without the
// screens, so that a Linux machine can check it within a minute.
let package = Package(
    name: "OmniDocs",
    platforms: [.iOS(.v18)],
    dependencies: [
        .package(path: "Packages/ArchiveEngine"), .package(path: "Packages/CoreStorage"),
        .package(path: "Packages/FormsEngine"), .package(path: "Packages/OfficeEngine"), .package(path: "Packages/PDFEngine"),
        .package(path: "Packages/TextCore"),
    ],
    targets: [
        .target(
            name: "OmniDocs",
            dependencies: [
                .product(name: "ArchiveCore", package: "ArchiveEngine"),
                .product(name: "StorageCore", package: "CoreStorage"),
                .product(name: "FormsCore", package: "FormsEngine"),
                .product(name: "FormulaCore", package: "OfficeEngine"),
                .product(name: "OOXMLCore", package: "OfficeEngine"),
                .product(name: "SheetCore", package: "OfficeEngine"),
                .product(name: "SlideCore", package: "OfficeEngine"),
                .product(name: "WordCore", package: "OfficeEngine"),
                .product(name: "PDFCore", package: "PDFEngine"),
                "TextCore",
            ],
            path: "App",
            exclude: ["Tests", "UITests", "Resources"],
            sources: [
                "Shared/Models", "Features/Archive/Models", "Features/FileHub/Models", "Features/PDF/Models",
                "Features/Convert/Models", "Features/Forms/Models",
                "Features/Sheet/Models", "Features/Slides/Models", "Features/Word/Models",
                "Launch/DemoSheet.swift",
                "Launch/DemoSlides.swift", "Launch/DemoSurvey.swift", "Launch/DemoWord.swift",
            ]
        ),
        .testTarget(
            name: "OmniDocsTests",
            dependencies: [
                "OmniDocs",
                .product(name: "ArchiveEngine", package: "ArchiveEngine"),
                .product(name: "CoreStorage", package: "CoreStorage"),
                .product(name: "StorageTestSupport", package: "CoreStorage"),
                .product(name: "PDFCore", package: "PDFEngine"),
                "TextCore",
            ],
            path: "App/Tests",
            sources: ["Models"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
