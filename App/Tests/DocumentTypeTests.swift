import Foundation
import Testing
import UniformTypeIdentifiers

/// Runs inside the app, so the types declared in Info.plist count.
struct DocumentTypeTests {
    @Test(arguments: [
        ("zip", "public.zip-archive"),
        ("rar", "com.rarlab.rar-archive"),
        ("pdf", "com.adobe.pdf"),
        ("docx", "org.openxmlformats.wordprocessingml.document"),
        ("doc", "com.microsoft.word.doc"),
        ("xlsx", "org.openxmlformats.spreadsheetml.sheet"),
        ("xls", "com.microsoft.excel.xls"),
        ("csv", "public.comma-separated-values-text"),
        ("pptx", "org.openxmlformats.presentationml.presentation"),
        ("ppt", "com.microsoft.powerpoint.ppt"),
    ])
    func systemKnowsTheType(fileExtension: String, identifier: String) {
        #expect(UTType(filenameExtension: fileExtension)?.identifier == identifier)
    }

    @Test func appOffersToOpenWhatItKnows() throws {
        let list = Bundle.main.object(forInfoDictionaryKey: "CFBundleDocumentTypes")
        let declared = try #require(list as? [[String: Any]])
        let types = declared.compactMap { $0["LSItemContentTypes"] as? [String] }.flatMap(\.self)
        #expect(Set(types) == ["public.zip-archive", "com.rarlab.rar-archive", "com.adobe.pdf"])
    }
}
