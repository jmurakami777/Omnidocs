import PDFCore
import SwiftUI

/// A PDF file over the whole window: the pages, and everything that can be done with them.
struct PDFScreen: View {
    /// What is open around the pages.
    struct Display {
        var panel = PDFPanel.Tab.pages
        var showsPanel = false
        var isSearching = false
        var isAskingForPage = false
        var sheet: PDFSheet?
        /// Lies over everything else while the user arranges the pages.
        var organizer: PDFOrganizer?
        /// The name of the field that the user has touched on a page.
        var field: String?
        /// The one that the user has worked with last.
        var tool = PDFTool.highlight
    }

    @Environment(\.dismiss) private var dismiss
    @State private var display = Display()
    /// The new order of the pages. It is written when the screen for it has left.
    @State private var arrangement: PDFArrangement?
    let model: PDFModel
    let preferences: PDFPreferences

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.desk)
                .navigationTitle(model.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { PDFToolbar(model: model, preferences: preferences, display: $display, close: close) }
                // Otherwise the text of a dark page shows through.
                .toolbarBackground(.visible, for: .bottomBar)
        }
        .webLinks()
        .pdfSheets(model, $display)
        .fullScreenCover(item: $display.organizer, onDismiss: arrange) { organizer in
            PDFOrganizerView(organizer: organizer, model: model) { arrangement = $0 }
        }
        .pdfQuestions(model.questions, isActive: display.organizer == nil)
        .alert("This did not work", isPresented: showsProblem) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.problem ?? "")
        }
        .task { await model.open() }
        .savesByItself(model)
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
            PDFReader(model: model, preferences: preferences, display: $display)
        }
    }

    /// Only when all changes are safe, or when the user does not want them.
    private func close() {
        Task { if await model.close() { dismiss() } }
    }

    private func arrange() {
        guard let arrangement else { return }
        self.arrangement = nil
        Task { await model.attempt { try await model.arrange(arrangement) } }
    }

    private var showsProblem: Binding<Bool> {
        Binding { model.problem != nil && display.organizer == nil } set: { if !$0 { model.problem = nil } }
    }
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
                if isWrong { WrongPasswordLabel() }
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

// MARK: Saving

extension View {
    /// Writes the changes into the file when the user makes a pause or leaves the app.
    fileprivate func savesByItself(_ model: PDFModel) -> some View { modifier(PDFSaving(model: model)) }
}

private struct PDFSaving: ViewModifier {
    private struct Version: Equatable {
        let stage: PDFStage.ID?
        let changes: PDFChanges?
    }

    private static let pause = Duration.seconds(20)

    @Environment(\.scenePhase) private var phase
    let model: PDFModel

    func body(content: Content) -> some View {
        content
            // Every change starts the time anew.
            .task(id: Version(stage: model.stage?.id, changes: model.stage?.changes)) {
                guard model.hasUnsavedChanges, (try? await Task.sleep(for: Self.pause)) != nil else { return }
                // The next change shall not stop the work.
                Task { await model.saveQuietly() }
            }
            .onChange(of: phase) { _, phase in
                switch phase {
                case .background: JobKeeper.finish("Saving") { await model.saveQuietly() }
                // What did not work while the device was locked works now.
                case .active: Task { await model.saveQuietly() }
                default: break
                }
            }
    }
}
