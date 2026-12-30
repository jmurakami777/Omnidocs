#if DEBUG
import ArchiveCore
import StorageCore
import UIKit

/// Invented files for the UI tests. Started with "-demo", the app shows these instead of the user's own.
enum DemoFiles {
    static let isWanted = ProcessInfo.processInfo.arguments.contains("-demo")
    static let isDark = ProcessInfo.processInfo.arguments.contains("-dark")
    static let password = "demo"

    /// iOS cannot create RAR files. These two were written by hand. The second one is the first of two parts.
    private static let material = """
    UmFyIRoHAQDFGjMyAwEAAMFiKIg2AgIpBCmkgwLYjpPZAAEn0J/RgNC40LvQvtC20LXQvdC40Y8v0KLQsNCx0LvQuNGG0LAuY3N20KDQsNC30L\
    TQtdC7LNCh0YPQvNC80LAK0JHRg9C80LDQs9CwLDEyMAoSbiG3IwICIQQhpIMCflZaKgABFNCf0YDQvtGC0L7QutC+0LsudHh00J/RgNC40LzQ\
    tdGAINC/0YDQvtGC0L7QutC+0LvQsC4KrvmgBxkCAhgEGKSDAvRhdp8AAQrslYjqsbQudHh07JiI7IucIOyViOqxtOyeheuLiOuLpC4KGbI6NQ\
    MFAAA=
    """
    private static let firstPart = "UmFyIRoHAQBTKjRFAwEAAWbIS3YUAhIGBAukgwLA/C3qAAEFYS50eHRIZWxsbyCPgj1CAwUAAQ=="

    private static let page = CGRect(x: 0, y: 0, width: 595, height: 842)

    static func create() throws -> URL {
        let root = URL.temporaryDirectory.appending(path: "Demo \(UUID().uuidString)")
        let documents = root.appending(path: "Documents")
        for name in ["Şertnamalar", "Справки", "회의 자료"] {
            try FileManager.default.createDirectory(
                at: documents.appending(path: name), withIntermediateDirectories: true
            )
        }
        let files: [(String, Data)] = [
            ("Annex 2.pdf", pdf("Annex 2")),
            ("Annex 10.pdf", pdf("Annex 10")),
            ("Çözgüt taslamasy.txt", Data("Türkmençe mysal: ä, ç, ž, ň, ö, ş, ü, ý.\n".utf8)),
            ("Справка о проекте.txt", Data("Пример текста: ёж, подъезд, щётка.\n".utf8)),
            ("보고서.txt", Data("예시 문서입니다.\n".utf8)),
            ("Budget.csv", Data("Item,Amount\nPaper,120\nTravel,800\n".utf8)),
            ("Photo.png", picture()),
            ("Şertnamalar/Agreement.pdf", pdf("Agreement")),
            ("Şertnamalar/Handbook.pdf", DemoPDF.handbook()),
            ("Şertnamalar/Application.pdf", DemoForm.data()),
            ("Şertnamalar/Scan.pdf", DemoPDF.scan()),
            ("회의 자료/Материалы.rar", Data(base64Encoded: material) ?? Data()),
            ("회의 자료/Scans.part1.rar", Data(base64Encoded: firstPart) ?? Data()),
        ]
        try DemoWord.write(to: documents.appending(path: "Şertnamalar/Report.docx"))
        try DemoSheet.write(to: documents.appending(path: "Şertnamalar/Budget.xlsx"))
        try DemoSlides.write(to: documents.appending(path: "Şertnamalar/Plan.pptx"), picture: picture())
        try DemoSurvey.write(to: documents.appending(path: "회의 자료/Visitors.omniform"))
        for (index, file) in files.enumerated() {
            let url = documents.appending(path: file.0)
            try file.1.write(to: url)
            let age = TimeInterval(index * 86_400 + 3_600)
            try FileManager.default.setAttributes(
                [.modificationDate: Date.now.addingTimeInterval(-age)], ofItemAtPath: url.path
            )
        }
        return root
    }

    /// Fills a screen, so that a test sees whether the file opens.
    private static var minutes: String {
        String(repeating: String(repeating: "예시 회의록입니다. ", count: 12) + "\n", count: 40)
    }

    static func pack(in root: URL, with tools: any ArchiveTools) async throws {
        let source = root.appending(path: "Source")
        let annexes = source.appending(path: "Приложения")
        try FileManager.default.createDirectory(at: annexes, withIntermediateDirectories: true)
        let files: [(URL, Data)] = [
            (source.appending(path: "Meselename.txt"), Data("1. Açylyş. 2. Çykyşlar. 3. Netijeler.\n".utf8)),
            (source.appending(path: "회의록.txt"), Data(minutes.utf8)),
            (annexes.appending(path: "Annex A.pdf"), pdf("Annex A")),
        ]
        for file in files { try file.1.write(to: file.0) }
        let content = try PackingList([annexes, files[0].0, files[1].0])
        let archive = root.appending(path: "Documents/Attachments.zip")
        try await tools.pack(content, into: archive, level: .normal, password: password) { _ in }
    }

    static func mark(in library: any FileLibrary) async throws {
        let important = try await library.createTag(named: "Möhüm", color: .red)
        let review = try await library.createTag(named: "На проверку", color: .blue)
        let annex = FilePath(.workspace, ["Annex 2.pdf"])
        let brief = FilePath(.workspace, ["Справка о проекте.txt"])
        try await library.setTag(important, on: [annex, brief], isOn: true)
        try await library.setTag(review, on: [brief], isOn: true)
        try await library.setFavourite(true, for: [annex])
        try await library.markOpened(annex)
    }

    private static func pdf(_ title: String) -> Data {
        UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            context.beginPage()
            title.draw(at: CGPoint(x: 60, y: 70), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 34)])
            for line in 0..<18 {
                UIColor.systemGray4.setFill()
                UIRectFill(CGRect(x: 60, y: 150 + line * 32, width: line % 5 == 4 ? 260 : 470, height: 10))
            }
        }
    }

    private static func picture() -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 640, height: 480)).pngData { context in
            for band in 0..<8 {
                UIColor(hue: 0.38 + CGFloat(band) * 0.03, saturation: 0.55, brightness: 0.75, alpha: 1).setFill()
                context.fill(CGRect(x: 0, y: band * 60, width: 640, height: 60))
            }
        }
    }
}
#endif
