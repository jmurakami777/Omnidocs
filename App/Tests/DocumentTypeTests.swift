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
        ("docm", "org.openxmlformats.wordprocessingml.document.macroenabled"),
        ("dotx", "org.openxmlformats.wordprocessingml.template"),
        ("dotm", "org.openxmlformats.wordprocessingml.template.macroenabled"),
        ("doc", "com.microsoft.word.doc"),
        ("omniform", "com.omnidocs.form"),
        ("xlsx", "org.openxmlformats.spreadsheetml.sheet"),
        ("xlsm", "org.openxmlformats.spreadsheetml.sheet.macroenabled"),
        ("xltx", "org.openxmlformats.spreadsheetml.template"),
        ("tsv", "public.tab-separated-values-text"),
        ("xls", "com.microsoft.excel.xls"),
        ("csv", "public.comma-separated-values-text"),
        ("pptx", "org.openxmlformats.presentationml.presentation"),
        ("pptm", "org.openxmlformats.presentationml.presentation.macroenabled"),
        ("potx", "org.openxmlformats.presentationml.template"),
        ("ppsx", "org.openxmlformats.presentationml.slideshow"),
        ("ppt", "com.microsoft.powerpoint.ppt"),
    ])
    func systemKnowsTheType(fileExtension: String, identifier: String) {
        #expect(UTType(filenameExtension: fileExtension)?.identifier == identifier)
    }

    @Test func appOffersToOpenWhatItKnows() throws {
        let list = Bundle.main.object(forInfoDictionaryKey: "CFBundleDocumentTypes")
        let declared = try #require(list as? [[String: Any]])
        let types = declared.compactMap { $0["LSItemContentTypes"] as? [String] }.flatMap(\.self)
        let word = "org.openxmlformats.wordprocessingml.", excel = "org.openxmlformats.spreadsheetml."
        let slides = "org.openxmlformats.presentationml."
        #expect(Set(types) == [
            "public.zip-archive", "com.rarlab.rar-archive", "com.adobe.pdf", word + "document",
            word + "document.macroenabled", word + "template", word + "template.macroenabled", "com.omnidocs.form",
            excel + "sheet", excel + "sheet.macroenabled", excel + "template", excel + "template.macroenabled",
            slides + "presentation", slides + "presentation.macroenabled", slides + "template", slides + "slideshow",
            "public.comma-separated-values-text", "public.tab-separated-values-text",
            "com.microsoft.word.doc", "com.microsoft.excel.xls", "com.microsoft.powerpoint.ppt",
        ])
    }
}
