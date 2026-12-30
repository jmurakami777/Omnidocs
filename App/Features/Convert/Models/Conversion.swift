import Foundation
import PDFCore
import SheetCore
import StorageCore

/// Into what a file can be turned.
enum ConversionTarget: String, CaseIterable, Identifiable, Sendable {
    case pdf, png, jpeg, txt, xlsx, csv

    var id: Self { self }

    var title: String {
        switch self {
        case .pdf: "PDF"
        case .png: "PNG pictures"
        case .jpeg: "JPEG pictures"
        case .txt: "Text"
        case .xlsx: "Excel"
        case .csv: "CSV"
        }
    }

    /// Excel files from before 2007.
    static func isOldSheet(_ name: String) -> Bool {
        ["xls", "xlt"].contains(FileName.split(name).fileExtension.lowercased())
    }

    var isPicture: Bool { self == .png || self == .jpeg }

    /// Everything that a file can become. Old files of Word and PowerPoint are only shown.
    static func all(for item: FileItem) -> [ConversionTarget] {
        guard !item.isFolder else { return [] }
        return switch FileName.split(item.name).fileExtension.lowercased() {
        case "docx", "docm", "dotx", "dotm": [.pdf, .txt]
        case "xlsx", "xlsm", "xltx", "xltm": [.pdf, .csv]
        case "xls", "xlt": [.xlsx, .pdf, .csv]
        case "csv", "tsv": [.xlsx, .pdf]
        case "pptx", "pptm", "potx", "potm", "ppsx", "ppsm": [.pdf]
        case "pdf": [.png, .jpeg, .txt]
        case "svg": []
        default: item.kind == .image ? [.pdf] : []
        }
    }
}

/// What the user has chosen before the work begins.
struct ConversionDraft: Equatable, Sendable {
    /// Of the pictures that are made from pages, in points for each inch.
    enum Resolution: Double, CaseIterable, Sendable {
        case small = 100, medium = 200, large = 300

        var title: String {
            switch self {
            case .small: "Small"
            case .medium: "Medium"
            case .large: "Large"
            }
        }
    }

    var items: [FileItem]
    let targets: [ConversionTarget]
    var target: ConversionTarget
    /// All pictures in one PDF file.
    var isJoined = true
    var resolution = Resolution.medium
    var separator = CSVWriter.Separator.comma

    /// Nil when there is nothing that all of these files can become.
    init?(_ items: [FileItem]) {
        guard let first = items.first else { return nil }
        let targets = ConversionTarget.all(for: first).filter { target in
            items.allSatisfy { ConversionTarget.all(for: $0).contains(target) }
        }
        guard let target = targets.first else { return nil }
        (self.items, self.targets, self.target) = (items, targets, target)
    }

    var canBeJoined: Bool { target == .pdf && items.count > 1 && items.allSatisfy { $0.kind == .image } }

    /// What becomes one result.
    var groups: [[FileItem]] { canBeJoined && isJoined ? [items] : items.map { [$0] } }
}

enum ConversionProblem: LocalizedError {
    case noText

    var errorDescription: String? {
        "It holds no text. If it is a scan, open it and choose \"Recognize text\" first."
    }
}
