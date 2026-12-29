import PDFCore
import PDFEngine
import PDFKit
import StorageCore
import SwiftUI

/// A PDF file over the whole window: the pages, and what helps to find the way through them.
struct PDFScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var document: PDFDocument?
    @State private var panel = PDFPanel.Tab.pages
    @State private var showsPanel = false
    @State private var isSearching = false
    @State private var isAskingForPage = false
    @State private var pageName = ""
    let model: PDFModel
    @Bindable var preferences: PDFPreferences

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.desk)
                .navigationTitle(model.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
        }
        .webLinks()
        .alert("This did not work", isPresented: showsProblem) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.problem ?? "")
        }
        .task { await model.open() }
        .onDisappear { Task { try? await model.remember() } }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .opening:
            ProgressView("Opening")
        case .locked(let isWrong):
            PDFUnlockView(name: model.name, isWrong: isWrong) { await model.unlock(with: $0) }
        case .failed(let message):
            ContentUnavailableView {
                Label("This PDF cannot be shown", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Try again") { Task { await model.open() } }.buttonStyle(.borderedProminent)
            }
        case .ready:
            pages
        }
    }

    // MARK: Pages

    private var pages: some View {
        ZStack {
            if let document {
                PDFPages(document: document, model: model, layout: preferences.layout, isInverted: isInverted)
                    // White minus a colour is the opposite colour.
                    .overlay { Color.white.blendMode(.difference).opacity(isInverted ? 1 : 0).allowsHitTesting(false) }
                    .ignoresSafeArea(edges: .bottom)
            } else {
                ProgressView()
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if isSearching {
                PDFSearchBar(search: model.search, showsList: showsResults) { isSearching = false }
            }
        }
        .task { await loadDocument() }
        .task(id: model.search.text) { await model.find() }
        .task(id: model.page) {
            // Someone who only passes by does not stay for a second.
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            try? await model.remember()
        }
        .inspector(isPresented: $showsPanel) {
            PDFPanel(model: model, tab: $panel, isSearching: isSearching) { showsPanel = false }
                .inspectorColumnWidth(min: 240, ideal: 300, max: 400)
                .presentationDetents([.medium, .large])
        }
        .alert("Go to page", isPresented: $isAskingForPage) {
            TextField("1 to \(model.info.pageCount)", text: $pageName)
                .keyboardType(model.info.labels == nil ? .numberPad : .default)
            Button("Cancel", role: .cancel) {}
            Button("Go") {
                if !model.go(toPageNamed: pageName) { model.problem = "There is no page \"\(pageName)\"." }
            }
        }
    }

    private var isInverted: Bool { preferences.paper.isInverted(inDarkMode: colorScheme == .dark) }

    /// The document for the screen, next to the one in which the search runs.
    private func loadDocument() async {
        guard document == nil, let source = model.source else { return }
        do {
            document = try await PDFDocument.load(source, password: model.password)
        } catch {
            model.problem = error.localizedDescription
        }
    }

    private var showsProblem: Binding<Bool> {
        Binding { model.problem != nil } set: { if !$0 { model.problem = nil } }
    }

    /// Whether the list of results is open.
    private var showsResults: Binding<Bool> {
        Binding { showsPanel && panel == .results } set: { isShown in
            if isShown { panel = .results }
            showsPanel = isShown
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Close", systemImage: "xmark") { dismiss() }
        }
        if model.phase == .ready {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Search", systemImage: "magnifyingglass") { isSearching.toggle() }
                    .keyboardShortcut("f")
                Menu("View", systemImage: "ellipsis.circle") { viewMenu }
            }
            ToolbarItemGroup(placement: .bottomBar) {
                Button("Pages and contents", systemImage: "sidebar.squares.right") {
                    if panel == .results { panel = .pages }
                    showsPanel.toggle()
                }
                Spacer()
                Button("\(model.info.title(of: model.page)) of \(model.info.pageCount)") {
                    pageName = ""
                    isAskingForPage = true
                }
                .monospacedDigit()
                .accessibilityLabel("Page \(model.info.title(of: model.page)) of \(model.info.pageCount)")
                .accessibilityHint("Goes to another page")
                .accessibilityIdentifier("page")
                Spacer()
                Button(
                    model.hasBookmark ? "Remove the bookmark" : "Add a bookmark",
                    systemImage: model.hasBookmark ? "bookmark.fill" : "bookmark"
                ) {
                    Task { await model.toggleBookmark() }
                }
            }
        }
    }

    @ViewBuilder private var viewMenu: some View {
        Picker("Pages", selection: $preferences.layout) {
            ForEach(PDFPreferences.Layout.allCases) { Text($0.title).tag($0) }
        }
        Picker("Paper", selection: $preferences.paper) {
            ForEach(PDFPreferences.Paper.allCases) { Text($0.title).tag($0) }
        }
        if let source = model.source {
            Section { ShareLink("Share or print", item: source) }
        }
    }
}

// MARK: Links

extension View {
    /// Asks before a web page opens, because a document can lead anywhere.
    fileprivate func webLinks() -> some View { modifier(WebLinks()) }
}

extension EnvironmentValues {
    /// What happens to a link on a page.
    @Entry var followLink: @MainActor (URL) -> Void = { _ in }
}

private struct WebLinks: ViewModifier {
    private static let schemes: Set<String> = ["http", "https", "mailto", "tel"]

    @Environment(\.openURL) private var openURL
    @State private var link: URL?
    @State private var isAsking = false

    func body(content: Content) -> some View {
        content
            .environment(\.followLink, { link in
                self.link = link
                isAsking = true
            })
            .alert(isKnown ? "Open this link?" : "This link cannot be opened", isPresented: $isAsking) {
                Button("Cancel", role: .cancel) {}
                if let link, isKnown { Button("Open") { openURL(link) } }
            } message: {
                Text(link?.absoluteString ?? "")
            }
    }

    private var isKnown: Bool { Self.schemes.contains(link?.scheme?.lowercased() ?? "") }
}

// MARK: Password

private struct PDFUnlockView: View {
    @State private var password = ""
    @State private var isTrying = false
    let name: String
    let isWrong: Bool
    let unlock: (String) async -> Void

    var body: some View {
        Form {
            Section {
                PasswordField(title: "Password", text: $password)
                    .submitLabel(.go)
                    .onSubmit(confirm)
                Button("Open", action: confirm).disabled(password.isEmpty || isTrying)
            } header: {
                if isWrong {
                    Label("The password was wrong.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .textCase(nil)
                }
            } footer: {
                Text("\"\(name)\" is protected. OmniDocs remembers the password only while the file is open.")
            }
        }
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 560)
    }

    private func confirm() {
        if password.isEmpty || isTrying { return }
        isTrying = true
        Task {
            await unlock(password)
            isTrying = false
        }
    }
}
