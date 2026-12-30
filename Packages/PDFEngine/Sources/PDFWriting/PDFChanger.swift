import CQpdf
import Foundation
import PDFCore

public struct PDFChanger: PDFChanging {
    private let drawing: any PDFLookDrawing

    public init(drawing: any PDFLookDrawing) {
        self.drawing = drawing
    }

    public func contents(of file: URL, password: String?) async throws -> PDFContents {
        try await QpdfWorker().run {
            try Self.contents(of: file, QpdfCall.open(file, password).password)
        }
    }

    public func sideTexts(of file: URL, password: String?) async throws -> [PDFSideText] {
        try await QpdfWorker().run {
            let password = try QpdfCall.open(file, password).password
            let objects = try QpdfCall.receive(password) { receiver, context in
                cqpdf_texts(file.path, password, receiver, context)
            }
            let decoder = JSONDecoder()
            return try objects.map { object in
                let line = try decoder.decode(SideText.self, from: Data(String(decoding: object, as: UTF8.self).utf8))
                return PDFSideText(key: line.key, text: line.text)
            }
        }
    }

    /// In the words of `Texts.cpp`.
    private struct SideText: Decodable {
        let key, text: String
    }

    public func write(
        _ version: PDFVersion, to target: URL, progress: @escaping PDFProgress
    ) async throws -> Set<PDFLoss> {
        try await QpdfWorker().run { [drawing] in
            let (protection, password) = try QpdfCall.open(version.file, version.password)
            let contents = try Self.contents(of: version.file, password)
            let passwords = try version.files.mapValues { try QpdfCall.open($0.url, $0.password).password }
            let recipe = PDFRecipe(version, contents: contents, passwords: passwords, date: .date(Date()))
            let pictures = recipe.looks.isEmpty ? Data() : try drawing.pages(with: recipe.looks)
            let losses = try Self.change(
                version.file, password, recipe: recipe.value, pictures: pictures, to: target, progress: progress
            )
            try QpdfCall.prove(target) {
                let new = try QpdfCall.read(target, password)
                guard let protection else { return new == nil }
                return new?.isAtLeast(protection) == true
            }
            try QpdfCall.prove(target, else: .cannotWrite) {
                try PDFProof(version, contents: contents).accepts(Self.contents(of: target, password))
            }
            return losses
        }
    }

    /// - Parameter pictures: a PDF. The recipe names its pages by their numbers.
    static func change(
        _ file: URL, _ password: String, recipe: PDFValue, pictures: Data, to target: URL,
        progress: @escaping PDFProgress
    ) throws -> Set<PDFLoss> {
        let names = try QpdfCall.write(target, password, progress) { report, receiver, context in
            Data(recipe.syntax.utf8).withUnsafeBytes { recipe in
                pictures.withUnsafeBytes { pictures in
                    cqpdf_change(
                        file.path, password, QpdfBytes(bytes: recipe.baseAddress, count: recipe.count),
                        QpdfBytes(bytes: pictures.baseAddress, count: pictures.count), target.path, report, receiver,
                        context
                    )
                }
            }
        }
        return Set(names.compactMap { PDFLoss(rawValue: String(decoding: $0, as: UTF8.self)) })
    }

    private static func contents(of file: URL, _ password: String) throws -> PDFContents {
        let objects = try QpdfCall.receive(password) { receiver, context in
            cqpdf_describe(file.path, password, receiver, context)
        }
        return try PDFDescription(objects).contents
    }
}
