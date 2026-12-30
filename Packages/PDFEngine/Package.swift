// swift-tools-version: 6.2
import PackageDescription

// `NoJPEG.cpp` takes the place of the first one. The next two are for other encryption libraries, the last one
// is a part of `sha2.c`.
let unused = ["Pl_DCT.cc", "QPDFCrypto_gnutls.cc", "QPDFCrypto_openssl.cc", "sph/md_helper.c"]
// Without content.
let empty = ["QPDFNameTreeObjectHelper.cc", "QPDFNumberTreeObjectHelper.cc"]

let package = Package(
    name: "PDFEngine",
    platforms: [.iOS(.v18)],
    products: [
        .library(name: "PDFCore", targets: ["PDFCore"]),
        .library(name: "PDFEngine", targets: ["PDFEngine"]),
        .library(name: "PDFWriting", targets: ["PDFWriting"]),
    ],
    dependencies: [.package(path: "../TextCore")],
    targets: [
        .target(name: "PDFCore", dependencies: ["TextCore"]),
        // PDFKit, PencilKit and Vision. Empty on Linux.
        .target(name: "PDFEngine", dependencies: ["PDFCore", "TextCore"]),
        .target(
            name: "CQpdf",
            exclude: ["README.md", "qpdf/LICENSE.txt", "qpdf/NOTICE.md"]
                + (unused + empty).map { "qpdf/libqpdf/\($0)" },
            cSettings: [
                .headerSearchPath("config"),
                .headerSearchPath("qpdf/include"),
                .headerSearchPath("qpdf/libqpdf"),
                .disableWarning("everything"),
            ],
            cxxSettings: [
                .headerSearchPath("config"),
                .headerSearchPath("qpdf/include"),
                .headerSearchPath("qpdf/libqpdf"),
                .disableWarning("everything"),
            ],
            linkerSettings: [.linkedLibrary("z"), .linkedLibrary("c++", .when(platforms: [.iOS]))]
        ),
        .target(name: "PDFWriting", dependencies: ["PDFCore", "CQpdf"]),
        .testTarget(name: "PDFCoreTests", dependencies: ["PDFCore", "TextCore"]),
        // Only on a Mac. They use what iOS brings along.
        .testTarget(
            name: "PDFEngineTests",
            dependencies: ["PDFCore", "PDFEngine", "PDFWriting"],
            resources: [.copy("Samples")]
        ),
        .testTarget(
            name: "PDFWritingTests",
            dependencies: ["PDFCore", "PDFWriting"],
            resources: [.copy("Samples")]
        ),
    ],
    swiftLanguageModes: [.v6],
    cxxLanguageStandard: .cxx20
)
