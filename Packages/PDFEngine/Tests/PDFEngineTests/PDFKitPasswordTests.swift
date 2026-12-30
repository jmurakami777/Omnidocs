#if canImport(PDFKit)
import CoreGraphics
import Foundation
import PDFKit
import Testing

/// Not a test of our code: finds out which binary form of a password PDFKit uses. Read the lines with "FACT".
@Suite(.serialized)
struct PDFKitPasswordTests {
    private static let words = [
        "latin": "müdir", "korean": "비밀번호", "mixed": "Açar 열쇠", "cyrillic": "ёлка", "plain": "пароль", "turkmen": "ýagşy",
    ]

    private func bytes(_ word: String, _ form: String) -> [UInt8] {
        let composed = word.precomposedStringWithCanonicalMapping
        let data: Data? = switch form {
        case "nfd": Data(word.decomposedStringWithCanonicalMapping.utf8)
        case "latin1": composed.data(using: .isoLatin1)
        case "macroman": composed.data(using: .macOSRoman)
        case "cp1251": composed.data(using: .windowsCP1251)
        case "cp1250": composed.data(using: .windowsCP1250)
        default: Data(composed.utf8)
        }
        return Array(data ?? Data()) + [0]
    }

    private func unlock(_ document: CGPDFDocument, _ bytes: [UInt8]) -> Bool {
        bytes.withUnsafeBufferPointer { buffer in
            buffer.withMemoryRebound(to: CChar.self) { characters in
                characters.baseAddress.map { document.unlockWithPassword($0) } ?? false
            }
        }
    }

    @Test func findsTheForm() throws {
        let folder = try #require(Bundle.module.url(forResource: "Passwords", withExtension: nil))
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        for file in files {
            let name = file.deletingPathExtension().lastPathComponent
            let parts = name.split(separator: "-").map(String.init)
            guard parts.count == 3, let word = Self.words[parts[1]] else { continue }
            var line: [String] = []
            for (label, form) in [
                ("composed", word.precomposedStringWithCanonicalMapping),
                ("decomposed", word.decomposedStringWithCanonicalMapping),
            ] {
                let document = try #require(PDFDocument(url: file))
                line.append("PDFKit \(label) \(document.unlock(withPassword: form))")
            }
            let raw = bytes(word, parts[2])
            if let document = CGPDFDocument(file as CFURL) { line.append("CG raw \(unlock(document, raw))") }
            let document = try #require(PDFDocument(url: file))
            if let inner = document.documentRef {
                let isOpen = unlock(inner, raw)
                line.append("inner raw \(isOpen) locked \(document.isLocked) text \(document.page(at: 0)?.string ?? "nil")")
                line.append("then PDFKit '' \(document.unlock(withPassword: "")) locked \(document.isLocked)")
            }
            print("FACT \(name): \(line.joined(separator: " | "))")
        }
    }

    /// Whether a page of an open CGPDFDocument draws, and whether PDFKit takes a file from memory.
    @Test func opensFromMemory() throws {
        let folder = try #require(Bundle.module.url(forResource: "Samples", withExtension: nil))
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            let data = try Data(contentsOf: file)
            let document = PDFDocument(data: data)
            print("FACT memory \(file.lastPathComponent): \(data.count) bytes, pages \(document?.pageCount ?? -1), "
                + "url \(document?.documentURL?.lastPathComponent ?? "nil"), text \(document?.page(at: 0)?.string?.prefix(20) ?? "nil")")
        }
    }
}
#endif
