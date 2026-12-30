import Foundation

/// A PDF as it is going to be saved: the file from before, and everything that is different.
public struct PDFVersion: Sendable {
    /// Another file whose pages are in the changes.
    public struct AddedFile: Hashable, Sendable {
        public let url: URL
        public let password: String?
        /// The table of contents gets a line with this name, and the contents of the file below it.
        public let title: String

        public init(url: URL, password: String? = nil, title: String) {
            self.url = url
            self.password = password
            self.title = title
        }
    }

    /// What becomes a part of the pages, so that nobody can change it any more.
    public enum Flattening: Sendable {
        case nothing, fields, everything
    }

    public let file: URL
    public let password: String?
    public let changes: PDFChanges
    public let files: [PDFSourceID: AddedFile]
    /// With a name, the first file also gets a line of its own in the table of contents, as when files are merged.
    public let title: String?
    public let flattening: Flattening
    /// Pages of which only a picture is left.
    public let images: [PDFPageID: Data]
    /// Text for pages that are pictures.
    public let words: [PDFPageID: [PDFWord]]
    /// Title, author and the other details about the document go.
    public let removesDetails: Bool

    public init(
        file: URL, password: String? = nil, changes: PDFChanges, files: [PDFSourceID: AddedFile] = [:],
        title: String? = nil, flattening: Flattening = .nothing, images: [PDFPageID: Data] = [:],
        words: [PDFPageID: [PDFWord]] = [:], removesDetails: Bool = false
    ) {
        self.file = file
        self.password = password
        self.changes = changes
        self.files = files
        self.title = title
        self.flattening = flattening
        self.images = images
        self.words = words
        self.removesDetails = removesDetails
    }
}

/// What a changed file does not have any more.
public enum PDFLoss: String, CaseIterable, Sendable {
    case signatures
    case xfa
    case tags
    case attachments
    case layers
    case scripts

    public var message: String {
        switch self {
        case .signatures: "The digital signatures are gone, because they are only valid for the unchanged file. "
            + "Their pictures are still there."
        case .xfa: "A second version of the form, which only Adobe Acrobat uses, was removed. "
            + "It would have shown the old answers."
        case .tags: "The description for screen readers was removed, because it no longer matched the pages."
        case .attachments: "The files attached to an added PDF were not taken over."
        case .layers: "The layers of an added PDF cannot be switched on and off any more."
        case .scripts: "The scripts of an added PDF were not taken over."
        }
    }
}

public protocol PDFChanging: Sendable {
    /// What can be changed in a file.
    func contents(of file: URL, password: String?) async throws -> PDFContents

    /// Every text that is not drawn on a page.
    func sideTexts(of file: URL, password: String?) async throws -> [PDFSideText]

    /// Writes a new file and proves that it contains what it should. `target` must not exist yet, and it is gone
    /// again when something fails. Passwords and rights stay as they were.
    func write(
        _ version: PDFVersion, to target: URL, progress: @escaping PDFProgress
    ) async throws -> Set<PDFLoss>
}
