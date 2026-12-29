import ArchiveCore
import Foundation

enum Sample {
    static let password = "password"
    static let names = ["Türkmençe/çözgüt.txt", "Документы/справка.txt", "문서/보고서.txt"]

    static func url(_ name: String) -> URL {
        Bundle.module.bundleURL.appendingPathComponent("Samples/\(name)")
    }

    static func content(of name: String) -> Data {
        Data(String(repeating: "\(name) - OmniDocs\n", count: 5_000).utf8)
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

    /// Everything inside, by its path. A folder has no content.
    func content() throws -> [String: Data?] {
        var result: [String: Data?] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: url.path) {
            let item = url.appendingPathComponent(path)
            let attributes = try FileManager.default.attributesOfItem(atPath: item.path)
            let isFolder = attributes[.type] as? FileAttributeType == .typeDirectory
            result.updateValue(isFolder ? nil : try Data(contentsOf: item), forKey: path)
        }
        return result
    }

    @discardableResult
    func write(_ text: String, to path: String) throws -> URL {
        let file = url.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        return file
    }
}

extension ArchiveReading {
    /// Extracts into a new folder and returns what is in it.
    func extracted(_ entries: [ArchiveEntry], password: String? = nil) async throws -> [String: Data?] {
        let folder = try TemporaryFolder()
        try await extract(entries, to: folder.url, password: password) { _ in }
        return try folder.content()
    }

    /// Extracts one file and returns what is in it.
    func data(_ entry: ArchiveEntry, password: String? = nil) async throws -> Data? {
        try await extracted([entry], password: password)[EntryPath(entry.path).string] ?? nil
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

/// Puts files together. Numbers in ZIP and RAR files start with the lowest byte.
struct Bytes {
    private(set) var data = Data()

    mutating func add16(_ numbers: UInt16...) {
        for number in numbers { withUnsafeBytes(of: number.littleEndian) { data.append(contentsOf: $0) } }
    }

    mutating func add32(_ numbers: UInt32...) {
        for number in numbers { withUnsafeBytes(of: number.littleEndian) { data.append(contentsOf: $0) } }
    }

    mutating func add(_ bytes: some Sequence<UInt8>) {
        data.append(contentsOf: bytes)
    }
}
