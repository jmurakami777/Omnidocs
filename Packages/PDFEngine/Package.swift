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
        .library(name: "PDFSecurity", targets: ["PDFSecurity"]),
    ],
    targets: [
        .target(name: "PDFCore"),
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
        .target(name: "PDFSecurity", dependencies: ["PDFCore", "CQpdf"]),
        // PDFKit, Vision and PencilKit. Empty on Linux.
        .target(name: "PDFEngine", dependencies: ["PDFCore"]),
        .testTarget(name: "PDFCoreTests", dependencies: ["PDFCore"]),
        .testTarget(
            name: "PDFSecurityTests",
            dependencies: ["PDFCore", "PDFSecurity"],
            resources: [.copy("Samples")]
        ),
        .testTarget(
            name: "PDFEngineTests",
            dependencies: ["PDFCore", "PDFEngine", "PDFSecurity"],
            resources: [.copy("Samples"), .copy("Protected")]
        ),
    ],
    swiftLanguageModes: [.v6],
    cxxLanguageStandard: .cxx20
)
