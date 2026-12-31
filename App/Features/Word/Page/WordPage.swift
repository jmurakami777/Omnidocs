import UIKit
import WebKit

/// The editor page in a web view. It works without a network, and nothing in it can reach one.
@MainActor
final class WordPage: NSObject, WordEditing {
    var view: WKWebView { web }
    var onEvent: (@MainActor (WordPageEvent) -> Void)?
    var pictures: WordPictureSource {
        get { files.pictures }
        set { files.pictures = newValue }
    }

    private let web: WordWebView
    private let files = WordPageFiles()
    private var isReady = false
    /// Everybody who needs the page before it is there.
    private var waiting: [CheckedContinuation<Void, any Error>] = []

    override init() {
        let configuration = WKWebViewConfiguration(), messages = WordPageMessages()
        configuration.websiteDataStore = .nonPersistent()
        // People can always make the text larger with two fingers. The page itself never does.
        configuration.ignoresViewportScaleLimits = true
        configuration.setURLSchemeHandler(files, forURLScheme: WordPageFiles.scheme)
        configuration.userContentController.add(messages, name: "editor")
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.watch, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        )
        web = WordWebView(frame: .zero, configuration: configuration)
        web.allowsLinkPreview = false
        web.scrollView.keyboardDismissMode = .interactive
        // Where WebKit has not drawn yet, there would be black.
        web.isOpaque = false
        web.backgroundColor = .white
        super.init()
        messages.page = self
        web.navigationDelegate = self
    }

    /// Tells the app about every mistake, also in a file that the page does not even accept. The app then opens the
    /// text again: a page that goes on with a mistake could lose something.
    private static let watch = """
        {
          const tell = (text) => window.webkit.messageHandlers.editor.postMessage({ type: "problem", text });
          window.addEventListener("error", ({ message, target }) => {
            if (message) tell(message);
            // A picture that cannot be shown has its own look.
            else if (target.localName !== "img") tell("Not loaded: " + (target.src || target.href));
          }, true);
          window.addEventListener("unhandledrejection", ({ reason }) => tell(String(reason)));
          window.addEventListener("securitypolicyviolation", ({ violatedDirective, blockedURI }) =>
            tell(violatedDirective + " refuses " + blockedURI));
        }
        """

    // MARK: Asking the page

    /// Starts the page if necessary, and waits until it can do something.
    private func ready() async throws {
        if isReady { return }
        if waiting.isEmpty { view.load(URLRequest(url: WordPageFiles.start)) }
        try await withCheckedThrowingContinuation { waiting.append($0) }
    }

    private func start(with result: Result<Void, any Error>) {
        let all = waiting
        waiting = []
        for continuation in all { continuation.resume(with: result) }
    }

    /// - Parameter body: gets the arguments by their names and gives back a text, or nothing.
    @discardableResult
    func call(_ body: String, _ arguments: [String: String] = [:]) async throws -> String {
        try await ready()
        do {
            return try await view.callAsyncJavaScript(body, arguments: arguments, contentWorld: .page) as? String ?? ""
        } catch {
            if (error as? WKError)?.code == .webContentProcessTerminated { throw WordPageError.stopped }
            let reason = (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String
            throw WordPageError.failed(reason ?? error.localizedDescription)
        }
    }

    /// Calls a function of the page.
    func ask<Answer: Decodable>(_ name: String, _ values: WordCommand.Value...) async throws -> Answer {
        let answer = try await call(
            "return JSON.stringify(window.editor[name](...JSON.parse(values)) ?? null)",
            ["name": name, "values": try Self.json(values)]
        )
        return try decode(answer)
    }

    func decode<Answer: Decodable>(_ answer: String) throws -> Answer {
        try JSONDecoder().decode(Answer.self, from: Data(answer.utf8))
    }

    private static func json(_ value: some Encodable) throws -> String {
        String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
    }

    // MARK: WordEditing

    func open(_ page: Data, changed: Data?) async throws -> Data {
        let unchanged = try await call("return window.editor.open(page, changed)", [
            "page": String(decoding: page, as: UTF8.self),
            "changed": String(decoding: changed ?? Data(), as: UTF8.self),
        ])
        return Data(unchanged.utf8)
    }

    func text() async throws -> Data { Data(try await call("return window.editor.text()").utf8) }

    func plainText() async throws -> String { try await ask("plainText") }

    func count() async throws -> WordCount { try await ask("count") }

    func run(_ command: WordCommand) async throws -> Bool {
        let answer = try await call(
            "return String(window.editor.run(name, ...JSON.parse(values)))",
            ["name": command.name, "values": try Self.json(command.values)]
        )
        return answer == "true"
    }

    func find(_ query: String, _ options: WordFindOptions) async throws -> WordFound {
        let answer = try await call(
            "return JSON.stringify(window.editor.find(query, JSON.parse(options)))",
            ["query": query, "options": try Self.json(options)]
        )
        return try JSONDecoder().decode(WordFound.self, from: Data(answer.utf8))
    }

    func moveFound(_ direction: Int) async throws -> WordFound {
        try await ask("moveFound", .number(Double(direction)))
    }

    func headings() async throws -> [WordHeading] { try await ask("headings") }

    func go(to heading: WordHeading) async throws {
        let _: Bool? = try await ask("goTo", .number(Double(heading.position)))
    }

    func commentedWords() async throws -> [WordCommentedWords] { try await ask("comments") }

    func setPaper(_ isPaper: Bool) async throws {
        let width = try await call(
            "return String(window.editor.setPaper(value === 'true') ?? '')", ["value": String(isPaper)]
        )
        web.paperWidth = Double(width)
    }

    // MARK: Messages

    fileprivate func receive(_ message: [String: String]) {
        switch message["type"] {
        case "ready":
            isReady = true
            web.keepThinLines()
            start(with: .success(()))
        case "state":
            guard let state = message["state"],
                  let selection = try? JSONDecoder().decode(WordSelection.self, from: Data(state.utf8)) else { return }
            onEvent?(.selection(selection))
        case "text": onEvent?(.text(Data((message["text"] ?? "").utf8)))
        default: stop(message["text"] ?? "")
        }
    }

    /// - Parameter reason: nil when there is nothing wrong with the page itself.
    private func stop(_ reason: String?) {
        let wasReady = isReady
        isReady = false
        start(with: .failure(reason.map(WordPageError.failed) ?? .stopped))
        if wasReady { onEvent?(.stopped(reason)) }
    }
}

extension WordPage: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        navigationAction.request.url == WordPageFiles.start ? .allow : .cancel
    }

    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation?, withError error: any Error
    ) {
        stop(error.localizedDescription)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { stop(nil) }
}

private final class WordWebView: WKWebView {
    /// The whole width of the paper fits into a narrow view. In a wide one it has its real size, in the middle. Nil:
    /// the text is as wide as the view.
    var paperWidth: Double? {
        didSet { fitPaper() }
    }

    /// Without Apple's bar above the keyboard. The app has one of its own.
    override var inputAccessoryView: UIView? { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        fitPaper()
    }

    private func fitPaper() {
        guard bounds.width > 0 else { return }
        let zoom = paperWidth.map { min(1, bounds.width / $0) } ?? 1
        guard abs(pageZoom - zoom) > 0.001 else { return }
        pageZoom = zoom
        keepThinLines()
    }

    /// Between two cells, WebKit rounds the halves of a line down. With three points of the screen for each point of
    /// the page, nothing is left of a line of half a point.
    func keepThinLines() {
        let least = traitCollection.displayScale > 2 ? 1.02 / pageZoom : 0
        evaluateJavaScript("document.documentElement.style.setProperty('--hair', '\(least)px')")
    }
}

/// WebKit holds on to whoever gets its messages, so that must not be the page itself.
private final class WordPageMessages: NSObject, WKScriptMessageHandler {
    weak var page: WordPage?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if let message = message.body as? [String: String] { page?.receive(message) }
    }
}
