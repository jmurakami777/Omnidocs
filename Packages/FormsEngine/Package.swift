// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "FormsEngine",
    platforms: [.iOS(.v18)],
    products: [
        .library(name: "FormsCore", targets: ["FormsCore"]),
    ],
    dependencies: [.package(path: "../OfficeEngine")],
    targets: [
        .target(name: "FormsCore", dependencies: [
            .product(name: "OOXMLCore", package: "OfficeEngine"), .product(name: "SheetCore", package: "OfficeEngine"),
        ]),
        .testTarget(name: "FormsCoreTests", dependencies: [
            "FormsCore", .product(name: "OOXMLCore", package: "OfficeEngine"),
            .product(name: "SheetCore", package: "OfficeEngine"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
