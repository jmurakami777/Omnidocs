import PDFCore
import SwiftUI
import UniformTypeIdentifiers

/// All pages of a file side by side: move, turn, crop, delete and add some, or make new files from them.
struct PDFOrganizerView: View {
    private enum Sheet: Identifiable {
        case crop(PDFPlacedPage, PDFCropDraft)
        case split

        var id: String {
            switch self {
            case .crop(let page, _): "crop \(page.id.value)"
            case .split: "split"
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @State private var sheet: Sheet?
    @State private var isAddingFiles = false
    @State private var isLeaving = false
    @State private var isMoving = false
    /// The pages that get the number which the user types.
    @State private var moved: Set<PDFPageID> = []
    @State private var number = ""
    let organizer: PDFOrganizer
    let model: PDFModel
    /// Takes over the new order. Called before this screen closes.
    let finish: (PDFArrangement) -> Void

    var body: some View {
        NavigationStack {
            PDFPageGrid(organizer: organizer, start: PDFPageID(model.page)) { page in menu(for: page) }
                .background(Theme.desk)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    DocumentMessages(notice: Bindable(model).notice, jobs: model.context.jobs)
                }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    upperButtons
                    lowerButtons
                }
                .toolbarBackground(.visible, for: .bottomBar)
        }
        .pdfQuestions(organizer.questions)
        .sheet(item: $sheet) { sheet in view(for: sheet) }
        .fileImporter(
            isPresented: $isAddingFiles, allowedContentTypes: [.pdf], allowsMultipleSelection: true, onCompletion: add
        )
        .alert("Which number shall they get?", isPresented: $isMoving) {
            TextField("1 to \(organizer.pages.count)", text: $number).keyboardType(.numberPad)
            Button("Cancel", role: .cancel) {}
            Button("Move") { organizer.move(moved, toNumber: number) }
        }
        .alert("Give up the changes to the pages?", isPresented: $isLeaving) {
            Button("Give up", role: .destructive) { dismiss() }
            Button("Stay here", role: .cancel) {}
        }
        .alert("This did not work", isPresented: showsProblem) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(organizer.problem ?? "")
        }
    }

    private var title: String {
        organizer.selection.isEmpty ? "Pages" : "\(organizer.selection.count) selected"
    }

    // MARK: Buttons

    @ToolbarContentBuilder private var upperButtons: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Cancel") {
                if organizer.isChanged { isLeaving = true } else { dismiss() }
            }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Undo", systemImage: "arrow.uturn.backward") { organizer.undo() }
                .keyboardShortcut("z")
                .disabled(!organizer.history.canUndo)
            Button("Redo", systemImage: "arrow.uturn.forward") { organizer.redo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!organizer.history.canRedo)
        }
        ToolbarItem(placement: .confirmationAction) {
            Button("Done") {
                if organizer.isChanged { finish(organizer.arrangement) }
                dismiss()
            }
        }
    }

    @ToolbarContentBuilder private var lowerButtons: some ToolbarContent {
        ToolbarItemGroup(placement: .bottomBar) {
            Button(organizer.isEverythingSelected ? "Select none" : "Select all") { organizer.toggleAll() }
            Spacer()
            Button("Turn", systemImage: "rotate.right") { organizer.rotate(organizer.selection, by: 90) }
                .disabled(organizer.selection.isEmpty)
            Spacer()
            Button("Delete", systemImage: "trash", role: .destructive) { organizer.delete(organizer.selection) }
                .disabled(organizer.selection.isEmpty)
            Spacer()
            Menu("Add", systemImage: "plus") {
                Button("Blank page", systemImage: "doc") { organizer.addBlankPage() }
                Button("Pages of other PDF files", systemImage: "doc.on.doc") { isAddingFiles = true }
            }
            Spacer()
            Menu("New PDF", systemImage: "doc.badge.plus") {
                Button("From the selected pages", systemImage: "checkmark.circle") {
                    extract([organizer.selectedPages])
                }
                .disabled(organizer.selection.isEmpty)
                Button("Split into several files", systemImage: "square.split.1x2") { sheet = .split }
                    .disabled(organizer.pages.count < 2)
            }
        }
    }

    @ViewBuilder private func menu(for page: PDFPlacedPage) -> some View {
        let pages = organizer.pages(at: page.id)
        Section(pages.count == 1 ? "1 page" : "\(pages.count) pages") {
            Button("Turn to the right", systemImage: "rotate.right") { organizer.rotate(pages, by: 90) }
            Button("Turn to the left", systemImage: "rotate.left") { organizer.rotate(pages, by: -90) }
            if let draft = organizer.cropDraft(for: page) {
                Button("Crop", systemImage: "crop") { sheet = .crop(page, draft) }
            }
            Button("Move to a number", systemImage: "arrow.left.arrow.right") {
                moved = pages
                number = ""
                isMoving = true
            }
            Button("New PDF", systemImage: "doc.badge.plus") {
                extract([organizer.pages.map(\.id).filter(pages.contains)])
            }
        }
        Button("Delete", systemImage: "trash", role: .destructive) { organizer.delete(pages) }
    }

    @ViewBuilder private func view(for sheet: Sheet) -> some View {
        switch sheet {
        case .crop(let page, let draft):
            PDFCropView(draft: draft, picture: PDFPagePicture(organizer: organizer, page: page)) { area in
                organizer.crop(organizer.pages(at: page.id), to: area)
            }
        case .split:
            PDFSplitView(draft: PDFSplitDraft(pageCount: organizer.pages.count)) { parts in
                let pages = organizer.pages.map(\.id)
                extract(parts.map { Array(pages[$0]) })
            }
        }
    }

    // MARK: Work

    private func add(_ result: Result<[URL], any Error>) {
        switch result {
        case .success(let files): Task { await organizer.add(files) }
        case .failure(let error): organizer.problem = error.localizedDescription
        }
    }

    private func extract(_ groups: [[PDFPageID]]) {
        Task {
            do {
                try await model.extract(groups, from: organizer.arrangement)
            } catch is CancellationError {
                // The user has stopped it.
            } catch {
                organizer.problem = error.localizedDescription
            }
        }
    }

    private var showsProblem: Binding<Bool> {
        Binding { organizer.problem != nil } set: { if !$0 { organizer.problem = nil } }
    }
}
