import SlideCore
import SwiftUI

/// A PowerPoint file over the whole window: the slide, all others beside it, and everything that can be done with them.
struct SlideScreen: View {
    /// What is open around the slide.
    struct Display {
        var dialog: SlideDialog?
        var pictureSource: PictureSource?
        /// A picture for the whole slide instead of one on it.
        var isForBackground = false
        var showsNotes = false
        /// The colours above the lower bar.
        var palette: SlidePalette?
        var show: PresenterModel?
    }

    enum PictureSource { case photos, files }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height
    @State private var display = Display()
    @State private var pictures = SlidePictures()
    let model: SlideModel

    var body: some View {
        NavigationStack {
            slides
                .background(Theme.desk)
                .navigationTitle(model.file.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { SlideToolbar(model: model, display: $display, close: close) }
                .toolbarBackground(.visible, for: .navigationBar)
        }
        .slideDialogs(model, pictures, $display)
        .documentQuestions(model.file.questions)
        .alert("This did not work", isPresented: showsProblem) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.file.problem ?? "")
        }
        .fullScreenCover(item: $display.show) { show in PresenterScreen(show: show, pictures: pictures) }
        .task { if model.phase == .opening { await model.open() } }
        .savesByItself(model.file)
    }

    private var slides: some View {
        ZStack {
            switch model.phase {
            case .ready: work
            case .opening: ProgressView("Opening")
            case .failed(let message): failure(message)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            DocumentMessages(notice: Bindable(model.file).notice, jobs: model.file.jobs)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.phase == .ready { SlideLowerBar(model: model, display: $display) }
        }
    }

    /// Beside the slide when there is room, otherwise below it.
    private var isWide: Bool { width == .regular || height == .compact }

    @ViewBuilder private var work: some View {
        if isWide {
            HStack(spacing: 0) {
                SlideFilmstrip(model: model, pictures: pictures, isVertical: true)
                    .frame(width: width == .regular ? 190 : 120)
                Divider()
                VStack(spacing: 0) {
                    canvas
                    notes
                }
            }
        } else {
            VStack(spacing: 0) {
                canvas
                if model.typing == nil {
                    notes
                    Divider()
                    SlideFilmstrip(model: model, pictures: pictures, isVertical: false).frame(height: 104)
                }
            }
        }
    }

    @ViewBuilder private var canvas: some View {
        if let deck = model.deck, let scene = model.scene {
            SlideCanvasView(
                model: model, pictures: pictures,
                content: .init(deck: deck, slide: model.slide, scene: scene, item: model.item, typing: model.typing)
            )
        }
    }

    @ViewBuilder private var notes: some View {
        if display.showsNotes, model.typing == nil {
            Divider()
            SlideNotesField(model: model).id(model.slide).frame(height: 120)
        }
    }

    private func failure(_ message: String) -> some View {
        ContentUnavailableView {
            Label("This file cannot be shown", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button("Try again") { Task { await model.open() } }.buttonStyle(.borderedProminent)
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

/// The canvas of UIKit.
private struct SlideCanvasView: UIViewRepresentable {
    let model: SlideModel
    let pictures: SlidePictures
    let content: SlideCanvas.Content

    func makeUIView(context: Context) -> SlideCanvas { SlideCanvas(model: model, pictures: pictures) }

    func updateUIView(_ canvas: SlideCanvas, context: Context) { canvas.show(content) }

    /// As large as there is room.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: SlideCanvas, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 240))
    }
}

/// What the speaker wants to say. Only they see it.
private struct SlideNotesField: View {
    @State private var text = ""
    @FocusState private var isWriting: Bool
    let model: SlideModel

    var body: some View {
        let slide = model.slide
        TextEditor(text: $text)
            .focused($isWriting)
            .font(.callout)
            .scrollContentBackground(.hidden)
            .padding(.horizontal, 12)
            .background(Theme.paper)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text("Notes for the speaker")
                        .font(.callout).foregroundStyle(Theme.quiet)
                        .padding(.horizontal, 17).padding(.vertical, 8)
                        .allowsHitTesting(false)
                }
            }
            .accessibilityLabel("Notes for the speaker")
            .accessibilityIdentifier("notes")
            .onAppear { text = model.notes }
            // Undo can change them too.
            .onChange(of: model.notes) { _, notes in if !isWriting { text = notes } }
            .task(id: text) {
                // Not with every letter.
                try? await Task.sleep(for: .milliseconds(400))
                if !Task.isCancelled { await model.setNotes(text, of: slide) }
            }
            .onDisappear { save(slide) }
            .onChange(of: isWriting) { _, isWriting in if !isWriting { save(slide) } }
    }

    private func save(_ slide: Int) {
        let text = text
        Task { await model.setNotes(text, of: slide) }
    }
}
