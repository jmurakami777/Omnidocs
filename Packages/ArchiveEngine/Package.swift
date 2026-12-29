// swift-tools-version: 6.2
import PackageDescription

var products: [Product] = [
    .library(name: "ArchiveCore", targets: ["ArchiveCore"])
]
var dependencies: [Package.Dependency] = []
var targets: [Target] = [
    .target(name: "ArchiveCore"),
    .testTarget(name: "ArchiveCoreTests", dependencies: ["ArchiveCore"]),
]

// Everything that needs Apple frameworks. Linux only builds and tests ArchiveCore.
#if os(macOS)
products.append(.library(name: "ArchiveEngine", targets: ["ArchiveEngine"]))
// The commit of 2.11.0-beta2. A tag can be moved, a commit cannot.
dependencies.append(.package(
    url: "https://github.com/abbeycode/UnrarKit.git",
    revision: "20b280e062395b559097e734d3af3500e5b78da9"
))
targets += [
    .target(
        name: "CMinizip",
        exclude: ["README.md", "LICENSE"],
        cSettings: [
            .define("HAVE_CRYPT_BACKEND"),
            .define("HAVE_ZLIB"),
            .define("ZLIB_COMPAT"),
            .define("HAVE_PKCRYPT"),
            .define("HAVE_WZAES"),
            .define("HAVE_ARC4RANDOM_BUF"),
            .define("_DARWIN_C_SOURCE"),
            .disableWarning("everything"),
        ],
        linkerSettings: [
            .linkedLibrary("z"),
            .linkedFramework("Security"),
            .linkedFramework("CoreFoundation"),
        ]
    ),
    .target(
        name: "ArchiveEngine",
        dependencies: [
            "ArchiveCore",
            "CMinizip",
            .product(name: "UnrarKit", package: "UnrarKit"),
        ]
    ),
    .testTarget(
        name: "ArchiveEngineTests",
        dependencies: ["ArchiveEngine", "ArchiveCore", .product(name: "UnrarKit", package: "UnrarKit")],
        resources: [.copy("Samples")]
    ),
]
#endif

let package = Package(
    name: "ArchiveEngine",
    platforms: [.iOS(.v18)],
    products: products,
    dependencies: dependencies,
    targets: targets,
    swiftLanguageModes: [.v6]
)
