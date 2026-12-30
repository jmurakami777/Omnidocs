import FormsCore
import Observation
import UIKit
import WebKit

/// The web page of Microsoft Forms. It stays open while the user looks at other places in the same window,
/// because Microsoft keeps unfinished answers only in the page.
@MainActor
@Observable
final class MicrosoftFormsPage: NSObject {
    private(set) var address: URL?
    private(set) var isLoading = false
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    /// Why there is no page at all. As soon as one is there it stays, because it can have unfinished answers.
    private(set) var problem: String?
    let questions = Prompt<MicrosoftFormsQuestion, Bool>()
    /// Gets each file that the page hands over. The file disappears afterwards.
    @ObservationIgnored var keep: (URL) async -> Void = { _ in }

    @ObservationIgnored private(set) lazy var view = makeView()
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private var downloads: [ObjectIdentifier: TemporaryCopy] = [:]
    @ObservationIgnored private var wanted: URL?
    @ObservationIgnored private var hasPage = false

    var isOpen: Bool { address != nil || isLoading || problem != nil }

    func open(_ link: URL) {
        problem = nil
        wanted = link
        view.load(URLRequest(url: link))
    }

    func reload() {
        if let link = view.url ?? wanted { open(link) }
    }

    func goBack() { view.goBack() }

    func goForward() { view.goForward() }

    func openInSafari() {
        if let link = view.url ?? wanted { UIApplication.shared.open(link) }
    }

    /// Signs out by forgetting everything that web pages have stored on this device.
    func forget() async {
        view.stopLoading()
        await WKWebsiteDataStore.default().removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast
        )
        observations = []
        view = makeView()
        (address, isLoading, canGoBack, canGoForward) = (nil, false, false, false)
        (problem, wanted, hasPage) = (nil, nil, false)
    }

    private func makeView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.preferences.isFraudulentWebsiteWarningEnabled = true
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsLinkPreview = false
        // Pages inside of the page change these without telling the delegate.
        // SAFETY: a web view belongs to the main thread and changes its values only there.
        observations = [
            view.observe(\.url) { [weak self] _, _ in MainActor.assumeIsolated { self?.update() } },
            view.observe(\.isLoading) { [weak self] _, _ in MainActor.assumeIsolated { self?.update() } },
            view.observe(\.canGoBack) { [weak self] _, _ in MainActor.assumeIsolated { self?.update() } },
            view.observe(\.canGoForward) { [weak self] _, _ in MainActor.assumeIsolated { self?.update() } },
        ]
        return view
    }

    private func update() {
        (address, isLoading) = (view.url, view.isLoading)
        (canGoBack, canGoForward) = (view.canGoBack, view.canGoForward)
    }

    private func ask(_ title: String, _ message: String, yes: String?) async -> Bool {
        (try? await questions.ask(MicrosoftFormsQuestion(title: title, message: message, yes: yes))) ?? false
    }

    private func leave(to link: URL) {
        Task {
            guard await ask("Open this link outside of OmniDocs?", link.absoluteString, yes: "Open") else { return }
            await UIApplication.shared.open(link)
        }
    }

    fileprivate func fail(_ error: any Error) {
        let error = error as NSError
        // The user has stopped it, or it went on as a download.
        let isHarmless = error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled
            || error.domain == "WebKitErrorDomain" && error.code == 102
        if !isHarmless { tell(error.localizedDescription) }
    }

    private func tell(_ message: String) {
        guard hasPage else {
            problem = message
            return
        }
        Task { _ = await ask("This page cannot be shown", message, yes: nil) }
    }
}

extension MicrosoftFormsPage: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        guard let link = navigationAction.request.url else { return .cancel }
        if navigationAction.shouldPerformDownload { return .download }
        let isWhole = navigationAction.targetFrame?.isMainFrame ?? true
        switch MicrosoftForms.decision(for: link, isWhole: isWhole) {
        case .show:
            return .allow
        case .askToLeave:
            leave(to: link)
        case .refuse where isWhole:
            let target = link.host ?? link.scheme ?? ""
            tell("The page wanted to open \"\(target)\", and that is not an encrypted page.")
        case .refuse:
            break
        }
        return .cancel
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse
    ) async -> WKNavigationResponsePolicy {
        let answer = navigationResponse.response as? HTTPURLResponse
        let isFile = answer?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased().hasPrefix("attachment")
        return isFile == true || !navigationResponse.canShowMIMEType ? .download : .allow
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation?) { (hasPage, problem) = (true, nil) }

    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation?, withError error: any Error
    ) {
        fail(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation?, withError error: any Error) { fail(error) }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        hasPage = false
        problem = "iOS has closed the page to free memory. Answers that were not sent are lost."
    }
}

extension MicrosoftFormsPage: WKUIDelegate {
    /// There is only one page. Forms replace it, and everything else opens in Safari.
    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard let link = navigationAction.request.url else { return nil }
        if MicrosoftForms.isForm(link) {
            open(link)
        } else if ["https", "mailto", "tel"].contains(link.scheme?.lowercased() ?? "") {
            leave(to: link)
        }
        return nil
    }

    func webView(
        _ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo
    ) async {
        _ = await ask(title(of: frame), message, yes: nil)
    }

    func webView(
        _ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo
    ) async -> Bool {
        await ask(title(of: frame), message, yes: "OK")
    }

    private func title(of frame: WKFrameInfo) -> String { "The page \(frame.securityOrigin.host) says" }
}

extension MicrosoftFormsPage: WKDownloadDelegate {
    func download(
        _ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String
    ) async -> URL? {
        let name = FormExport.harmless(suggestedFilename), host = response.url?.host ?? "the page"
        let size = response.expectedContentLength
        let details = size > 0 ? " (\(size.formatted(.byteCount(style: .file))))" : ""
        guard await ask("Save \"\(name)\"\(details)?", "It comes from \(host) and goes to Files.", yes: "Save"),
            let copy = try? await TemporaryCopy({ [$0.appendingPathComponent(name)] }) else { return nil }
        downloads[ObjectIdentifier(download)] = copy
        return try? copy.file()
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let copy = downloads.removeValue(forKey: ObjectIdentifier(download)) else { return }
        Task {
            if let file = try? copy.file() { await keep(file) }
            withExtendedLifetime(copy) {}
        }
    }

    func download(_ download: WKDownload, didFailWithError error: any Error, resumeData: Data?) {
        downloads[ObjectIdentifier(download)] = nil
        let error = error as NSError
        guard error.code != NSURLErrorCancelled else { return }
        Task { _ = await ask("The file was not saved", error.localizedDescription, yes: nil) }
    }
}
