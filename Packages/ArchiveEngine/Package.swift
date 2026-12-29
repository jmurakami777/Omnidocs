// swift-tools-version: 6.2
import PackageDescription

// ZIP uses the encryption of Apple, and on Linux, where the tests also run, that of OpenSSL.
#if os(macOS)
let foreignCrypto = "mz_crypt_openssl.c"
#else
let foreignCrypto = "mz_crypt_apple.c"
#endif

// Other files of UnRAR include these. They must not be built on their own.
let unrarIncludes = [
    "arccmt", "arcread", "blake2s_sse", "blake2sp", "cmdfilter", "cmdmix", "coder", "crypt1", "crypt2", "crypt3",
    "crypt5", "dll", "hardlinks", "log", "model", "suballoc", "uicommon", "uisilent", "ulinks", "unpack15",
    "unpack20", "unpack30", "unpack50", "unpack50frag", "unpackinline", "uowners", "win32stm",
]

let package = Package(
    name: "ArchiveEngine",
    platforms: [.iOS(.v18)],
    products: [
        .library(name: "ArchiveCore", targets: ["ArchiveCore"]),
        .library(name: "ArchiveEngine", targets: ["ArchiveEngine"]),
    ],
    dependencies: [.package(path: "../TextCore")],
    targets: [
        .target(name: "ArchiveCore", dependencies: ["TextCore"]),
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
        .target(
            name: "CUnrar",
            exclude: ["README.md", "unrar/license.txt", "unrar/acknow.txt"] + unrarIncludes.map { "unrar/\($0).cpp" },
            cxxSettings: [
                .define("RARDLL"),
                .define("SILENT"),
                // One error state per thread, see CUnrar.cpp.
                .define("ErrHandler", to: "(*rar_error_handler())"),
                .disableWarning("everything"),
            ],
            linkerSettings: [.linkedLibrary("c++", .when(platforms: [.iOS]))]
        ),
        .target(name: "ArchiveEngine", dependencies: ["ArchiveCore", "CMinizip", "CUnrar"]),
        .testTarget(name: "ArchiveCoreTests", dependencies: ["ArchiveCore"]),
        .testTarget(
            name: "ArchiveEngineTests",
            dependencies: ["ArchiveCore", "ArchiveEngine"],
            resources: [.copy("Samples")]
        ),
    ],
    swiftLanguageModes: [.v6],
    cxxLanguageStandard: .gnucxx14
)
