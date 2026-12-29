import Foundation

enum Sample {
    static let password = "password"

    static func url(_ name: String) -> URL {
        Bundle.module.bundleURL.appendingPathComponent("Samples/\(name)")
    }
}

/// A folder that disappears when the test is done.
final class TemporaryFolder {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }
}

/// The checksum that ZIP and RAR use, written separately so the tests do not trust the libraries.
func crc32(_ data: Data) -> UInt32 {
    ~data.reduce(~UInt32(0)) { checksum, byte in
        (0..<8).reduce(checksum ^ UInt32(byte)) { value, _ in
            value & 1 == 1 ? (value >> 1) ^ 0xEDB8_8320 : value >> 1
        }
    }
}
