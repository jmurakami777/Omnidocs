import SwiftUI
import WebKit

struct WordPageView: UIViewRepresentable {
    let page: WordPage

    func makeUIView(context: Context) -> WKWebView { page.view }

    func updateUIView(_ view: WKWebView, context: Context) {}
}
