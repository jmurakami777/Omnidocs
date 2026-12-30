import Foundation
import PDFCore

/// A folder that disappears with the test.
final class SampleFolder {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)

    init() throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    func write(_ data: Data, to name: String = "plain.pdf") throws -> URL {
        let file = url.appendingPathComponent(name)
        try data.write(to: file)
        return file
    }
}

/// PDF files written by hand, not packed, so that a test can look for something in them.
enum SamplePDF {
    static let text = "Hello from OmniDocs"

    /// One page with one line of text.
    static var data: Data {
        let content = "BT /F1 24 Tf 72 720 Td (\(text)) Tj ET"
        return file([
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R "
                + "/Resources << /Font << /F1 5 0 R >> >> >>",
            stream(content),
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
        ])
    }

    static func stream(_ content: String, entries: String = "") -> String {
        "<< \(entries) /Length \(content.utf8.count) >>\nstream\n\(content)\nendstream"
    }

    /// The first object is the root. The numbers of the objects count from 1.
    static func file(_ objects: [String]) -> Data {
        var file = "%PDF-1.4\n"
        var places: [String] = []
        for (index, object) in objects.enumerated() {
            places.append(String(format: "%010d 00000 n \n", file.utf8.count))
            file += "\(index + 1) 0 obj\n\(object)\nendobj\n"
        }
        let start = file.utf8.count
        file += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n" + places.joined()
        file += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(start)\n%%EOF\n"
        return Data(file.utf8)
    }
}

/// Draws with the few signs that every reader knows. The app has real fonts for that.
struct PlainDrawing: PDFLookDrawing {
    func pages(with looks: [PDFLook]) throws -> Data {
        let pages = looks.enumerated().flatMap { index, look in
            [
                "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 \(look.area.width) \(look.area.height)] "
                    + "/Contents \(5 + 2 * index) 0 R /Resources << /Font << /F1 3 0 R >> >> >>",
                SamplePDF.stream(content(of: look)),
            ]
        }
        let kids = looks.indices.map { "\(4 + 2 * $0) 0 R" }.joined(separator: " ")
        return SamplePDF.file([
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [\(kids)] /Count \(looks.count) >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
        ] + pages)
    }

    private func content(of look: PDFLook) -> String {
        let area = look.area
        switch look {
        case .mark(let mark):
            let color = "\(mark.color.red) \(mark.color.green) \(mark.color.blue)"
            if let text = mark.text { return "\(color) rg " + line(text, size: 12, y: area.height - 14) }
            return "\(color) RG 2 w 1 1 \(max(area.width - 2, 1)) \(max(area.height - 2, 1)) re S"
        case .field(let field):
            switch field.content {
            case .text(let text, _): return "0 g " + line(text, size: 11, y: 5)
            case .lines(let lines, let chosen):
                return "0 g " + chosen.sorted().map { line(lines[$0], size: 9, y: 5) }.joined(separator: " ")
            case .button(let isOn, _): return isOn ? "0 g 3 3 \(area.width - 6) \(area.height - 6) re f" : ""
            }
        case .words(let words, _):
            return "3 Tr " + words.map { word in
                "BT /F1 10 Tf \(word.corners[0].x) \(word.corners[0].y) Td (\(word.text)) Tj ET"
            }.joined(separator: " ")
        case .image: return "0.8 g 20 20 \(area.width - 40) \(area.height - 40) re f"
        }
    }

    private func line(_ text: String, size: Double, y: Double) -> String {
        "BT /F1 \(size) Tf 3 \(y) Td (\(text.filter { $0.isASCII && !"()\\".contains($0) })) Tj ET"
    }
}

/// The same numbers in every run, so that a failure can be repeated.
struct Repeatable: RandomNumberGenerator {
    private var state: UInt64 = 2026

    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state ^ (state >> 29)
    }
}
