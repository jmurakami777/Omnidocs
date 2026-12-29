import Foundation
import Observation
import PDFCore

/// A signature drawn by hand. It is a picture of a signature, not a certificate.
struct PDFSignature: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let strokes: [PDFStroke]
    /// Width divided by height.
    let ratio: Double

    /// Nil when nothing was drawn. The points may use any unit, with the origin at the bottom.
    init?(points: [[PDFPoint]], lineWidth: Double) {
        guard let mark = PDFMark.drawing(points, on: PDFPageID(0), color: .black, lineWidth: lineWidth),
              case .drawing(let strokes) = mark.content else { return nil }
        id = UUID()
        self.strokes = strokes
        ratio = mark.area.width / mark.area.height
    }
}

/// The signatures of the user. They stay on this device and are readable only while it is unlocked.
@MainActor
@Observable
final class PDFSignatures {
    static let limit = 10

    private(set) var all: [PDFSignature] = []
    var problem: String?
    @ObservationIgnored private let file: URL
    @ObservationIgnored private var isLoaded = false

    init(file: URL) {
        self.file = file
    }

    func load() {
        if isLoaded { return }
        guard FileManager.default.fileExists(atPath: file.path) else { return isLoaded = true }
        do {
            all = try JSONDecoder().decode([PDFSignature].self, from: Data(contentsOf: file))
            isLoaded = true
        } catch {
            problem = "Your saved signatures cannot be read. \(error.localizedDescription)"
        }
    }

    /// The newest one comes first.
    func add(_ signature: PDFSignature) { save(Array(([signature] + all).prefix(Self.limit))) }

    func delete(_ signature: PDFSignature) { save(all.filter { $0.id != signature.id }) }

    private func save(_ signatures: [PDFSignature]) {
        // Without this, signatures that could not be read would be lost.
        guard isLoaded else { return }
        do {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            let data = try JSONEncoder().encode(signatures)
            #if canImport(Darwin)
            try data.write(to: file, options: [.atomic, .completeFileProtection])
            #else
            try data.write(to: file, options: .atomic)
            #endif
            all = signatures
        } catch {
            problem = "The signature could not be saved. \(error.localizedDescription)"
        }
    }
}
