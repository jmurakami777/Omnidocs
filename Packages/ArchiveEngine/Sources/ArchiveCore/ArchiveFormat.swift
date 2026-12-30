import Foundation

/// The archive types that can be opened. A file says at its start what it is, whatever its name says.
public enum ArchiveFormat: Equatable, Sendable {
    case zip, rar

    private static let signatures: [(format: ArchiveFormat, bytes: [UInt8])] = [
        (.zip, [0x50, 0x4B, 0x03, 0x04]),
        (.zip, [0x50, 0x4B, 0x05, 0x06]), // without any file inside
        (.rar, [0x52, 0x61, 0x72, 0x21, 0x1A, 0x07]),
    ]

    public init(of archive: URL) throws {
        guard let file = try? FileHandle(forReadingFrom: archive) else { throw ArchiveError.cannotOpen }
        defer { try? file.close() }
        let start = try file.read(upToCount: 8) ?? Data()
        guard let match = Self.signatures.first(where: { start.starts(with: $0.bytes) }) else {
            throw ArchiveError.notAnArchive
        }
        self = match.format
    }

    /// The name for what is inside: "Annex" for "Annex.zip" and for "Annex.part01.rar".
    public static func title(of fileName: String) -> String {
        let ending = #"(\.part[0-9]+)?\.rar$|\.[^.]*$"#
        let title = fileName.replacingOccurrences(of: ending, with: "", options: [.regularExpression, .caseInsensitive])
        return title.isEmpty || title.hasPrefix(".") ? "Archive" : title
    }

    /// Whether a tap on a file with this name should open it as an archive.
    public static func canOpen(fileExtension: String) -> Bool {
        ["zip", "rar"].contains(fileExtension.lowercased())
    }
}
