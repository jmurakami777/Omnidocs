import Foundation

/// Puts pictures onto the pages of a PDF file, in their order.
typealias PicturePrinting = @Sendable ([URL], String, URL, ProgressHandler) async throws -> Void

/// What the app needs for Office files and what only Apple's systems can do.
struct OfficeTools: Sendable {
    /// Excel files need it to make rows as high as their texts.
    let sheetMeasure: SheetMeasure
    let slides: SlideTools
    let word: @MainActor @Sendable () -> any WordPrinting
    let printSheets: SheetPrinting
    let printPictures: PicturePrinting
}
