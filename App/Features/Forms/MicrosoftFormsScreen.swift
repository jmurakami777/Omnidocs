import StorageCore
import SwiftUI
import WebKit

/// Forms of Microsoft, on their own web page. Microsoft offers no other way to send answers.
struct MicrosoftFormsScreen: View {
    @Environment(HubModel.self) private var hub
    let page: MicrosoftFormsPage
    @State private var link = ""
    @State private var isForgetting = false

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.desk)
            .navigationTitle("Microsoft Forms")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { if page.isOpen { toolbar } }
            .alert(question?.title ?? "", isPresented: hasQuestion, presenting: question) { question in
                if let yes = question.yes {
                    Button("Cancel", role: .cancel) { page.questions.answer(false) }
                    Button(yes) { page.questions.answer(true) }
                } else {
                    Button("OK", role: .cancel) { page.questions.answer(true) }
                }
            } message: { question in
                Text(question.message)
            }
            .confirmationDialog(
                "Sign out of Microsoft Forms?", isPresented: $isForgetting, titleVisibility: .visible
            ) {
                Button("Sign out", role: .destructive) { Task { await page.forget() } }
            } message: {
                Text("OmniDocs forgets the sign-in and closes the page. Answers that were not sent are lost.")
            }
            .onAppear { page.keep = { [hub] file in await hub.add([file], to: FilePath()) } }
    }

    @ViewBuilder private var content: some View {
        if let problem = page.problem {
            ContentUnavailableView {
                Label("This page cannot be shown", systemImage: "wifi.exclamationmark")
            } description: {
                Text("""
                    \(problem)

                    Microsoft Forms needs the internet. Your own forms in OmniDocs also work without it.
                    """)
            } actions: {
                Button("Try again") { page.reload() }.buttonStyle(.borderedProminent)
            }
        } else if page.isOpen {
            MicrosoftFormsView(view: page.view)
                .ignoresSafeArea(.container, edges: .bottom)
                .safeAreaInset(edge: .top, spacing: 0) { owner }
        } else {
            welcome
        }
    }

    /// People type a password here, so they should see who gets it.
    private var owner: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.fill").imageScale(.small).accessibilityHidden(true)
            Text(page.address?.host ?? "Loading").lineLimit(1).truncationMode(.head)
            if page.isLoading { ProgressView().controlSize(.mini) }
        }
        .font(.footnote)
        .foregroundStyle(Theme.quiet)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(.bar)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("page owner")
    }

    private var welcome: some View {
        Form {
            Section {
                Button("Open Microsoft Forms", systemImage: "globe") {
                    if let start = URL(string: MicrosoftForms.start) { page.open(start) }
                }
            } footer: {
                Text("""
                    This is the web page of Microsoft. It needs the internet, and you sign in there with your \
                    Microsoft account. OmniDocs does not read what you type.
                    """)
            }
            Section {
                TextField("Link to a form", text: $link, axis: .vertical)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("form link")
                Button("Fill in this form") { if let form { page.open(form) } }.disabled(form == nil)
            } header: {
                Text("Fill in a form of somebody else")
            } footer: {
                if form == nil, !link.isEmpty { Text("This is not a link to Microsoft Forms.") }
            }
        }
        .scrollContentBackground(.hidden)
    }

    private var form: URL? { MicrosoftForms.link(in: link) }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Back", systemImage: "chevron.left.circle") { page.goBack() }.disabled(!page.canGoBack)
            Menu("More", systemImage: "ellipsis.circle") {
                Button("Forward", systemImage: "chevron.right.circle") { page.goForward() }
                    .disabled(!page.canGoForward)
                Button("Load again", systemImage: "arrow.clockwise") { page.reload() }
                Button("Open in Safari", systemImage: "safari") { page.openInSafari() }
                Button("Sign out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                    isForgetting = true
                }
            }
        }
    }

    private var question: MicrosoftFormsQuestion? { page.questions.question }

    private var hasQuestion: Binding<Bool> {
        Binding { question != nil } set: { if !$0 { page.questions.answer(nil) } }
    }
}

private struct MicrosoftFormsView: UIViewRepresentable {
    let view: WKWebView

    func makeUIView(context: Context) -> WKWebView { view }

    func updateUIView(_ view: WKWebView, context: Context) {}
}
