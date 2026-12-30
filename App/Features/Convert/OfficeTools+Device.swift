extension OfficeTools {
    static let device = OfficeTools(
        sheetMeasure: SheetText.measure, slides: .device, word: { WordPrinter() }, printSheets: SheetPrinter.writePDF,
        printPictures: PicturePrinter.writePDF
    )
}
