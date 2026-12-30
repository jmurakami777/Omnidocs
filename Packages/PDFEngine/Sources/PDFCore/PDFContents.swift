import Foundation

/// The number of an object in a file.
public struct PDFObjectID: Hashable, Sendable {
    public let number, generation: Int

    public init(_ number: Int, _ generation: Int = 0) {
        self.number = number
        self.generation = generation
    }
}

/// What the app can change in a PDF.
public struct PDFContents: Equatable, Sendable {
    public struct Page: Hashable, Sendable {
        /// What readers show, in the units of the page before it is turned.
        public let area: PDFArea
        /// Clockwise: 0, 90, 180 or 270 degrees.
        public let turn: Int

        public init(area: PDFArea, turn: Int = 0) {
            self.area = area
            self.turn = turn
        }
    }

    public let pages: [Page]
    /// Without links, form fields and everything that is hidden or locked. Later ones cover earlier ones.
    public let marks: [PDFMark]
    public let form: PDFForm
    /// Every change makes a signature worthless.
    public let isSigned: Bool
    /// The form exists a second time in a format that only Adobe uses. It goes when a value changes, because
    /// Acrobat would show the old values.
    public let hasXFA: Bool
    /// The file has no pictures of its fields and wants every reader to draw them.
    public let needsLooks: Bool
    public let attachmentCount: Int

    public init(
        pages: [Page], marks: [PDFMark] = [], form: PDFForm = PDFForm([]), isSigned: Bool = false,
        hasXFA: Bool = false, needsLooks: Bool = false, attachmentCount: Int = 0
    ) {
        self.pages = pages
        self.marks = marks
        self.form = form
        self.isSigned = isSigned
        self.hasXFA = hasXFA
        self.needsLooks = needsLooks
        self.attachmentCount = attachmentCount
    }
}
