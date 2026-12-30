import SwiftUI
import WordCore

/// A Word file over the whole window: the text, and everything that can be done with it.
struct WordScreen: View {
    /// What is open around the text.
    struct Display {
        var isSearching = false
        var showsComments = false
        var sheet: WordSheet?
        /// Where the next picture comes from.
        var pictureSource: PictureSource?
    }

    enum PictureSource { case photos, files }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var width
    @State private var display = Display()
    /// Made only once, because a web page needs time and memory.
    @State private var page: WordPage?
    let model: WordModel

    var body: some View {
        NavigationStack {
            text
                .background(Theme.desk)
                .navigationTitle(model.file.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { WordToolbar(model: model, display: $display, close: close) }
                .toolbarBackground(.visible, for: .navigationBar)
                .inspector(isPresented: $display.showsComments) {
                    WordCommentsView(model: model, display: $display, isSheet: width == .compact)
                        .inspectorColumnWidth(min: 240, ideal: 300, max: 400)
                        .presentationDetents([.medium, .large])
                }
        }
        .wordSheets(model, $display)
        .webLinks()
        .documentQuestions(model.file.questions)
        .alert("This did not work", isPresented: showsProblem) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.file.problem ?? "")
        }
        .task {
            let page = page ?? WordPage()
            self.page = page
            if model.phase == .opening { await model.open(in: page) }
        }
        .onChange(of: scenePhase) { _, phase in model.isActive = phase != .background }
        .savesByItself(model.file)
        // Only the body has comments.
        .onChange(of: model.story) { display.showsComments = false }
    }

    private var text: some View {
        ZStack {
            if let page { WordPageView(page: page).opacity(model.phase == .ready ? 1 : 0) }
            switch model.phase {
            case .ready: EmptyView()
            case .opening: ProgressView("Opening")
            case .failed(let message): failure(message)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            DocumentMessages(notice: Bindable(model.file).notice, jobs: model.file.jobs)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                if let margin = model.margin { WordMarginBar(title: margin) { Task { await model.show(.body) } } }
                if display.isSearching { WordSearchBar(model: model) { display.isSearching = false } }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.phase == .ready { WordFormatBar(model: model, display: $display) { page?.view.endEditing(true) } }
        }
    }

    private func failure(_ message: String) -> some View {
        ContentUnavailableView {
            Label("This file cannot be shown", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button("Try again") {
                Task { if let page { await model.open(in: page) } }
            }
            .buttonStyle(.borderedProminent)
        }
    }

    /// Only when all changes are safe, or when the user does not want them.
    private func close() {
        Task { if await model.file.close() { dismiss() } }
    }

    private var showsProblem: Binding<Bool> {
        Binding { model.file.problem != nil } set: { if !$0 { model.file.problem = nil } }
    }
}

/// Reminds the user that the text on the screen is a header or a footer.
private struct WordMarginBar: View {
    let title: String
    let finish: () -> Void

    var body: some View {
        HStack {
            Text(title).font(.subheadline.weight(.medium))
            Spacer()
            Button("Done", action: finish).fontWeight(.semibold).frame(minHeight: 44)
        }
        .padding(.horizontal, 16)
        .background(.bar)
    }
}
