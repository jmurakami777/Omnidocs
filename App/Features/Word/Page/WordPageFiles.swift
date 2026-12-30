import Foundation
import UniformTypeIdentifiers
import WebKit

/// Gives the page its own files, and the pictures of the text. There is nothing else that it could ask for.
@MainActor
final class WordPageFiles: NSObject, WKURLSchemeHandler {
    static let scheme = "omnidocs-editor"
    // SAFETY: A fixed address without any special signs.
    static let start = URL(string: "\(scheme)://page/index.html")!

    var pictures: WordPictureSource = { _ in nil }
    private var tasks: [ObjectIdentifier: Task<Void, Never>] = [:]

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        let id = ObjectIdentifier(urlSchemeTask), url = urlSchemeTask.request.url, pictures = pictures
        tasks[id] = Task {
            let answer = await Self.answer(to: url, pictures)
            // WebKit does not take any answer after `stop`.
            guard tasks.removeValue(forKey: id) != nil else { return }
            guard let url, let answer, let response = HTTPURLResponse(
                url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": answer.type, "Content-Length": String(answer.data.count)]
            ) else { return urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist)) }
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(answer.data)
            urlSchemeTask.didFinish()
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {
        tasks.removeValue(forKey: ObjectIdentifier(urlSchemeTask))?.cancel()
    }

    private nonisolated static func answer(to url: URL?, _ pictures: WordPictureSource) async -> WordPictureData? {
        guard let url else { return nil }
        if url.path() == "/media" {
            guard let name = url.query(percentEncoded: false) else { return nil }
            return await pictures(name)
        }
        let names = url.pathComponents.dropFirst()
        guard !names.contains(".."), let folder = Bundle.main.url(forResource: "Editor", withExtension: nil),
              let data = try? Data(contentsOf: names.reduce(folder) { $0.appending(path: $1) }) else { return nil }
        return WordPictureData(data: data, type: type(of: url.pathExtension))
    }

    /// The system's name for scripts is not one that a page accepts.
    private nonisolated static func type(of fileExtension: String) -> String {
        switch fileExtension {
        case "js": "text/javascript"
        case "html": "text/html; charset=utf-8"
        default: UTType(filenameExtension: fileExtension)?.preferredMIMEType ?? "application/octet-stream"
        }
    }
}
