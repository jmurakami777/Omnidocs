// swift-tools-version: 6.2
import PackageDescription

var dependencies: [Package.Dependency] = []
var engineDependencies: [Target.Dependency] = ["ArchiveCore", "CMinizip"]
var testDependencies: [Target.Dependency] = ["ArchiveCore", "ArchiveEngine"]

// RAR needs Objective-C, so it exists on Apple systems only. ZIP is also built and tested on Linux,
// there with the encryption of OpenSSL instead of Apple's.
#if os(macOS)
let foreignCrypto = "mz_crypt_openssl.c"
let rarSources: [String] = []
let rarTests: [String] = []
// The commit of 2.11.0-beta2. A tag can be moved, a commit cannot.
dependencies.append(.package(
    url: "https://github.com/abbeycode/UnrarKit.git",
    revision: "20b280e062395b559097e734d3af3500e5b78da9"
))
engineDependencies.append(.product(name: "UnrarKit", package: "UnrarKit"))
testDependencies.append(.product(name: "UnrarKit", package: "UnrarKit"))
#else
let foreignCrypto = "mz_crypt_apple.c"
let rarSources = ["RarReader.swift"]
let rarTests = ["RarInterfaceTests.swift", "RarTests.swift"]
#endif

let package = Package(
    name: "ArchiveEngine",
    platforms: [.iOS(.v18)],
    products: [
        .library(name: "ArchiveCore", targets: ["ArchiveCore"]),
        .library(name: "ArchiveEngine", targets: ["ArchiveEngine"]),
    ],
    dependencies: dependencies,
    targets: [
        .target(name: "ArchiveCore"),
        .target(
            name: "CMinizip",
            exclude: ["README.md", "LICENSE", foreignCrypto],
            cSettings: [
                .define("HAVE_CRYPT_BACKEND"),
                .define("HAVE_ZLIB"),
                .define("ZLIB_COMPAT"),
                .define("HAVE_PKCRYPT"),
                .define("HAVE_WZAES"),
                .define("HAVE_ARC4RANDOM_BUF"),
                .define("_DARWIN_C_SOURCE", .when(platforms: [.iOS])),
                .define("_GNU_SOURCE", .when(platforms: [.linux])),
                .disableWarning("everything"),
            ],
            linkerSettings: [
                .linkedLibrary("z"),
                .linkedLibrary("crypto", .when(platforms: [.linux])),
                .linkedFramework("Security", .when(platforms: [.iOS])),
                .linkedFramework("CoreFoundation", .when(platforms: [.iOS])),
            ]
        ),
        .target(name: "ArchiveEngine", dependencies: engineDependencies, exclude: rarSources),
        .testTarget(name: "ArchiveCoreTests", dependencies: ["ArchiveCore"]),
        .testTarget(
            name: "ArchiveEngineTests",
            dependencies: testDependencies,
            exclude: rarTests,
            resources: [.copy("Samples")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
